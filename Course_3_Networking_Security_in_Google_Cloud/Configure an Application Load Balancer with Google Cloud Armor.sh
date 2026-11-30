echo
#Configure an Application Load Balancer with Google Cloud Armor

#!/bin/bash
# =============================================================================
# GSP215 - Configure an Application Load Balancer with Google Cloud Armor
# All-in-one CLI script (run in Cloud Shell)
# =============================================================================

set -u

gcloud auth login --no-launch-browser
export PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)
export ZONE=$(gcloud compute project-info describe \
  --format="value(commonInstanceMetadata.items[google-compute-default-zone])")
export REGION_1=${ZONE%-*}

# ----------------------------- User Inputs -----------------------------------
#DEFAULT_PROJECT=$(gcloud config get-value project 2>/dev/null)

#read -p "Enter PROJECT_ID [${DEFAULT_PROJECT}]: " PROJECT_ID
#PROJECT_ID=${PROJECT_ID:-$DEFAULT_PROJECT}

#read -p "Enter REGION_1 (first backend region) [us-east4]: " REGION_1
#REGION_1=${REGION_1:-us-east4}

read -p "Enter REGION_2 (second backend region): " REGION_2
export REGION_2

read -p "Enter siege-vm ZONE: " SIEGE_REGION
#ZONE=${ZONE:-europe-west1-c}

# Derive the siege-vm region from the zone (europe-west1-c -> europe-west1)
export SIEGE_REGION

echo
echo "PROJECT_ID  = $PROJECT_ID"
echo "REGION_1    = $REGION_1"
echo "REGION_2    = $REGION_2"
echo "ZONE        =  $SIEGE_REGION"
echo

gcloud config set project "$PROJECT_ID" --quiet
gcloud services enable compute.googleapis.com logging.googleapis.com --quiet

STARTUP_SCRIPT_URL="gs://spls/gsp215/gcpnet/httplb/startup.sh"

# ----------------------------------------------------------------------------
# Task 1. Firewall rules (HTTP + health check)
# ----------------------------------------------------------------------------
echo ">>> Task 1: Creating firewall rules..."

gcloud compute firewall-rules create default-allow-http \
  --project="$PROJECT_ID" \
  --network=default \
  --direction=INGRESS \
  --action=allow \
  --rules=tcp:80 \
  --source-ranges=0.0.0.0/0 \
  --target-tags=http-server --quiet

gcloud compute firewall-rules create default-allow-health-check \
  --project="$PROJECT_ID" \
  --network=default \
  --direction=INGRESS \
  --action=allow \
  --rules=tcp \
  --source-ranges=130.211.0.0/22,35.191.0.0/16 \
  --target-tags=http-server --quiet

# Make sure SSH is allowed (needed for siege-vm); ignore error if it already exists
gcloud compute firewall-rules create default-allow-ssh \
  --project="$PROJECT_ID" \
  --network=default \
  --direction=INGRESS \
  --action=allow \
  --rules=tcp:22 \
  --source-ranges=0.0.0.0/0 --quiet 2>/dev/null || true

# ----------------------------------------------------------------------------
# Task 2. Instance templates and managed instance groups
# ----------------------------------------------------------------------------
echo ">>> Task 2: Creating instance templates..."

# Global templates; --region only scopes the subnet
gcloud compute instance-templates create "${REGION_1}-template" \
  --project="$PROJECT_ID" \
  --machine-type=e2-micro \
  --network=default \
  --subnet=default \
  --region="$REGION_1" \
  --tags=http-server \
  --metadata=startup-script-url="$STARTUP_SCRIPT_URL" --quiet

gcloud compute instance-templates create "${REGION_2}-template" \
  --project="$PROJECT_ID" \
  --machine-type=e2-micro \
  --network=default \
  --subnet=default \
  --region="$REGION_2" \
  --tags=http-server \
  --metadata=startup-script-url="$STARTUP_SCRIPT_URL" --quiet

echo ">>> Creating managed instance groups..."

for R in "$REGION_1" "$REGION_2"; do
  gcloud compute instance-groups managed create "${R}-mig" \
    --project="$PROJECT_ID" \
    --template="${R}-template" \
    --size=1 \
    --region="$R" --quiet

  # Named port required by the backend service (port-name http -> 80)
  gcloud compute instance-groups set-named-ports "${R}-mig" \
    --project="$PROJECT_ID" \
    --named-ports=http:80 \
    --region="$R" --quiet

  gcloud compute instance-groups managed set-autoscaling "${R}-mig" \
    --project="$PROJECT_ID" \
    --region="$R" \
    --min-num-replicas=1 \
    --max-num-replicas=2 \
    --target-cpu-utilization=0.80 \
    --cool-down-period=45 --quiet
done

echo ">>> Waiting for MIGs to become stable..."
for R in "$REGION_1" "$REGION_2"; do
  gcloud compute instance-groups managed wait-until "${R}-mig" \
    --stable --region="$R" --project="$PROJECT_ID" --timeout=600
done

echo ">>> Backend VM instances:"
gcloud compute instances list --project="$PROJECT_ID" \
  --filter="name~'^${REGION_1}-mig|^${REGION_2}-mig'" \
  --format="table(name,zone.basename(),networkInterfaces[0].accessConfigs[0].natIP:label=EXTERNAL_IP,status)"

# ----------------------------------------------------------------------------
# Task 3. Application Load Balancer
# ----------------------------------------------------------------------------
echo ">>> Task 3: Configuring the Application Load Balancer..."

# Health check (TCP, port 80; 5s interval, 5s timeout, 2 healthy/unhealthy)
gcloud compute health-checks create tcp http-health-check \
  --project="$PROJECT_ID" \
  --port=80 \
  --check-interval=5s \
  --timeout=5s \
  --healthy-threshold=2 \
  --unhealthy-threshold=2 --quiet

# Backend service (Global external Application LB), logging enabled at sample rate 1
gcloud compute backend-services create http-backend \
  --project="$PROJECT_ID" \
  --global \
  --load-balancing-scheme=EXTERNAL_MANAGED \
  --protocol=HTTP \
  --port-name=http \
  --health-checks=http-health-check \
  --enable-logging \
  --logging-sample-rate=1 --quiet

# Backend 1: RATE mode, max 50 RPS per instance, capacity 100%
gcloud compute backend-services add-backend http-backend \
  --project="$PROJECT_ID" \
  --global \
  --instance-group="${REGION_1}-mig" \
  --instance-group-region="$REGION_1" \
  --balancing-mode=RATE \
  --max-rate-per-instance=50 \
  --capacity-scaler=1.0 --quiet

# Backend 2: UTILIZATION mode, max 80%, capacity 100%
gcloud compute backend-services add-backend http-backend \
  --project="$PROJECT_ID" \
  --global \
  --instance-group="${REGION_2}-mig" \
  --instance-group-region="$REGION_2" \
  --balancing-mode=UTILIZATION \
  --max-utilization=0.80 \
  --capacity-scaler=1.0 --quiet

# URL map (this is the "load balancer" named http-lb)
gcloud compute url-maps create http-lb \
  --project="$PROJECT_ID" \
  --default-service=http-backend --quiet

# Target HTTP proxy
gcloud compute target-http-proxies create http-lb-target-proxy \
  --project="$PROJECT_ID" \
  --url-map=http-lb --quiet

# Frontend - IPv4 (ephemeral, port 80)
gcloud compute forwarding-rules create http-lb-forwarding-rule \
  --project="$PROJECT_ID" \
  --global \
  --load-balancing-scheme=EXTERNAL_MANAGED \
  --network-tier=PREMIUM \
  --ip-version=IPV4 \
  --target-http-proxy=http-lb-target-proxy \
  --ports=80 --quiet

# Frontend - IPv6 (ephemeral, port 80)
gcloud compute forwarding-rules create http-lb-forwarding-rule-ipv6 \
  --project="$PROJECT_ID" \
  --global \
  --load-balancing-scheme=EXTERNAL_MANAGED \
  --network-tier=PREMIUM \
  --ip-version=IPV6 \
  --target-http-proxy=http-lb-target-proxy \
  --ports=80 --quiet

LB_IP_v4=$(gcloud compute forwarding-rules describe http-lb-forwarding-rule \
  --global --project="$PROJECT_ID" --format="get(IPAddress)")
LB_IP_v6=$(gcloud compute forwarding-rules describe http-lb-forwarding-rule-ipv6 \
  --global --project="$PROJECT_ID" --format="get(IPAddress)")

echo "LB_IP_v4 = $LB_IP_v4"
echo "LB_IP_v6 = $LB_IP_v6"

# ----------------------------------------------------------------------------
# Task 4. Test the load balancer
# ----------------------------------------------------------------------------
echo ">>> Task 4: Waiting for the load balancer to serve traffic (can take up to ~10 min)..."

for i in $(seq 1 60); do
  CODE=$(curl -s -o /dev/null -w "%{http_code}" "http://${LB_IP_v4}")
  echo "Attempt $i: HTTP $CODE"
  [ "$CODE" = "200" ] && break
  sleep 15
done

echo ">>> Response from the load balancer:"
curl -s "http://${LB_IP_v4}" | head -n 20

# Create siege-vm
echo ">>> Creating siege-vm in $ZONE..."
gcloud compute instances create siege-vm \
  --project="$PROJECT_ID" \
  --zone="$ZONE" \
  --machine-type=e2-medium --quiet

echo ">>> Waiting for SSH to become ready on siege-vm..."
for i in $(seq 1 20); do
  if gcloud compute ssh siege-vm --zone="$ZONE" --project="$PROJECT_ID" \
      --quiet --command="echo ssh-ready" 2>/dev/null | grep -q ssh-ready; then
    break
  fi
  sleep 15
done

echo ">>> Installing siege and running the stress test (120 seconds)..."
gcloud compute ssh siege-vm --zone="$ZONE" --project="$PROJECT_ID" --quiet \
  --command="sudo apt-get update -y && sudo apt-get -y install siege && export LB_IP=${LB_IP_v4} && siege -c 150 -t120s http://\$LB_IP"

echo ">>> Stress test complete. Check traffic spread in Console:"
echo "    Network Services > Load balancing > http-lb > Monitoring"

# ----------------------------------------------------------------------------
# Task 5. Denylist siege-vm with Cloud Armor
# ----------------------------------------------------------------------------
echo ">>> Task 5: Creating Cloud Armor policy..."

SIEGE_IP=$(gcloud compute instances describe siege-vm \
  --zone="$ZONE" --project="$PROJECT_ID" \
  --format="get(networkInterfaces[0].accessConfigs[0].natIP)")
echo "SIEGE_IP = $SIEGE_IP"

# Default rule (priority 2147483647) is created automatically as Allow
gcloud compute security-policies create denylist-siege \
  --project="$PROJECT_ID" \
  --description="Denylist the siege-vm IP" --quiet

# Deny rule, priority 1000, 403 Forbidden
gcloud compute security-policies rules create 1000 \
  --project="$PROJECT_ID" \
  --security-policy=denylist-siege \
  --description="Deny siege-vm" \
  --src-ip-ranges="${SIEGE_IP}/32" \
  --action=deny-403 --quiet

# Attach to the backend service
gcloud compute backend-services update http-backend \
  --project="$PROJECT_ID" \
  --global \
  --security-policy=denylist-siege --quiet

# ----------------------------------------------------------------------------
# Verify the security policy
# ----------------------------------------------------------------------------
echo ">>> Verifying: siege-vm should now receive 403 Forbidden (policy may take a few minutes)..."

for i in $(seq 1 30); do
  OUT=$(gcloud compute ssh siege-vm --zone="$ZONE" --project="$PROJECT_ID" --quiet \
        --command="curl -s http://${LB_IP_v4}" 2>/dev/null)
  echo "Attempt $i: $OUT" | head -c 300; echo
  echo "$OUT" | grep -q "403" && break
  sleep 15
done

echo ">>> From Cloud Shell (allowed by default rule):"
curl -s -o /dev/null -w "HTTP %{http_code}\n" "http://${LB_IP_v4}"

echo ">>> Re-running siege from siege-vm (no output expected; all requests are denied)..."
gcloud compute ssh siege-vm --zone="$ZONE" --project="$PROJECT_ID" --quiet \
  --command="export LB_IP=${LB_IP_v4}; siege -c 150 -t120s http://\$LB_IP" >/dev/null 2>&1 || true

echo ">>> Waiting 60s for logs to be available..."
sleep 60

echo ">>> Cloud Armor policy logs (denied requests):"
gcloud logging read \
  "resource.type=\"http_load_balancer\" AND jsonPayload.enforcedSecurityPolicy.name=\"denylist-siege\"" \
  --project="$PROJECT_ID" \
  --limit=3 \
  --format="table(timestamp,httpRequest.remoteIp,httpRequest.status,jsonPayload.enforcedSecurityPolicy.configuredAction,jsonPayload.enforcedSecurityPolicy.name)"

echo
echo "=============================================================="
echo " Lab completed successfully."
echo " LB IPv4 : $LB_IP_v4"
echo " LB IPv6 : $LB_IP_v6"
echo " Siege IP: $SIEGE_IP (denylisted via 'denylist-siege')"
echo "=============================================================="