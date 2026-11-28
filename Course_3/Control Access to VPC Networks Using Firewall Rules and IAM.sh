echo
#!/bin/bash
#=====================================================================
# GSP213 - Control Access to VPC Networks Using Firewall Rules and IAM
# All-in-one Cloud Shell script (Task 1, Task 2 and Task 3)
#
# Usage (in Cloud Shell):
#   bash gsp213_all_in_one.sh
#
# You will be asked for PROJECT_ID, REGION and ZONE. Press Enter to
# accept the default shown in [brackets].
#=====================================================================

#---------------------------------------------------------------------
# 0. Inputs (PROJECT_ID, REGION, ZONE)
#---------------------------------------------------------------------
gcloud auth login --no-launch-browser
export PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)
export ZONE=$(gcloud compute project-info describe \
  --format="value(commonInstanceMetadata.items[google-compute-default-zone])")
export REGION=${ZONE%-*}

gcloud config set project $PROJECT_ID
gcloud config set compute/region $REGION
gcloud config set compute/zone $ZONE

#DEFAULT_PROJECT_ID="$(gcloud config get-value project 2>/dev/null)"
#DEFAULT_PROJECT_ID="${DEFAULT_PROJECT_ID:-qwiklabs-gcp-01-5ce9388ac858}"

#read -r -p "Enter PROJECT_ID [${DEFAULT_PROJECT_ID}]: " PROJECT_ID
#PROJECT_ID="${PROJECT_ID:-$DEFAULT_PROJECT_ID}"

#read -r -p "Enter REGION [us-east1]: " REGION
#REGION="${REGION:-us-east1}"

#read -r -p "Enter ZONE [${REGION}-c]: " ZONE
#ZONE="${ZONE:-${REGION}-c}"

# Fixed names used in the lab
NETWORK="default"
BLUE_VM="blue"
GREEN_VM="green"
TEST_VM="test-vm"
NETWORK_TAG="web-server"
FIREWALL_RULE="allow-http-web-server"
SA_NAME="network-admin"
SA_EMAIL="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
KEY_FILE="$HOME/credentials.json"

# Remember the student account so we can switch back to it later
STUDENT_ACCOUNT="$(gcloud config get-value account 2>/dev/null)"

pause() { read -r -p "$1 Press Enter to continue... " _; }

echo
echo "=============================================="
echo " PROJECT_ID      : $PROJECT_ID"
echo " REGION          : $REGION"
echo " ZONE            : $ZONE"
echo " STUDENT ACCOUNT : $STUDENT_ACCOUNT"
echo "=============================================="

#gcloud config set project "$PROJECT_ID" --quiet
#gcloud config set compute/region "$REGION" --quiet
#gcloud config set compute/zone "$ZONE" --quiet
gcloud services disable compute.googleapis.com iam.googleapis.com --quiet
gcloud services enable compute.googleapis.com iam.googleapis.com --quiet

#---------------------------------------------------------------------
# TASK 1. Create the web servers
#---------------------------------------------------------------------
echo
echo ">>> TASK 1: Creating the web servers"

# Startup scripts (nginx + custom welcome page)
cat > /tmp/startup-blue.sh <<'EOF'
#!/bin/bash
apt-get update
apt-get install -y nginx-light
echo "<h1>Welcome to the blue server!</h1>" > /var/www/html/index.nginx-debian.html
EOF

cat > /tmp/startup-green.sh <<'EOF'
#!/bin/bash
apt-get update
apt-get install -y nginx-light
echo "<h1>Welcome to the green server!</h1>" > /var/www/html/index.nginx-debian.html
EOF

# Blue server - WITH the web-server network tag
if gcloud compute instances describe "$BLUE_VM" --zone="$ZONE" >/dev/null 2>&1; then
  echo "Instance '$BLUE_VM' already exists - skipping creation."
else
  gcloud compute instances create "$BLUE_VM" \
    --zone="$ZONE" \
    --image-family=debian-12 \
    --image-project=debian-cloud \
    --subnet="$NETWORK" \
    --tags="$NETWORK_TAG" \
    --metadata-from-file=startup-script=/tmp/startup-blue.sh
fi

# Green server - WITHOUT any network tag (untagged control instance)
if gcloud compute instances describe "$GREEN_VM" --zone="$ZONE" >/dev/null 2>&1; then
  echo "Instance '$GREEN_VM' already exists - skipping creation."
else
  gcloud compute instances create "$GREEN_VM" \
    --zone="$ZONE" \
    --image-family=debian-12 \
    --image-project=debian-cloud \
    --subnet="$NETWORK" \
    --metadata-from-file=startup-script=/tmp/startup-green.sh
fi

#---------------------------------------------------------------------
# TASK 2. Create the firewall rule and test HTTP connectivity
#---------------------------------------------------------------------
echo
echo ">>> TASK 2: Creating the tagged firewall rule"

echo "Existing firewall rules (note default-allow-internal):"
gcloud compute firewall-rules list --filter="network:$NETWORK" \
  --format="table(name,direction,sourceRanges.list():label=SRC_RANGES,allowed[].map().firewall_rule().list():label=ALLOW,targetTags.list():label=TARGET_TAGS)"

if gcloud compute firewall-rules describe "$FIREWALL_RULE" >/dev/null 2>&1; then
  echo "Firewall rule '$FIREWALL_RULE' already exists - skipping creation."
else
  gcloud compute firewall-rules create "$FIREWALL_RULE" \
    --network="$NETWORK" \
    --direction=INGRESS \
    --priority=1000 \
    --action=ALLOW \
    --rules=tcp:80,icmp \
    --source-ranges=0.0.0.0/0 \
    --target-tags="$NETWORK_TAG"
fi

# test-vm for internal reachability test
if gcloud compute instances describe "$TEST_VM" --zone="$ZONE" >/dev/null 2>&1; then
  echo "Instance '$TEST_VM' already exists - skipping creation."
else
  gcloud compute instances create "$TEST_VM" \
    --machine-type=e2-micro \
    --subnet="$NETWORK" \
    --zone="$ZONE"
fi

# Export IP addresses
export ZONE
export BLUE_EXTERNAL_IP=$(gcloud compute instances describe "$BLUE_VM" --zone="$ZONE" --format='get(networkInterfaces[0].accessConfigs[0].natIP)')
export GREEN_EXTERNAL_IP=$(gcloud compute instances describe "$GREEN_VM" --zone="$ZONE" --format='get(networkInterfaces[0].accessConfigs[0].natIP)')
export BLUE_INTERNAL_IP=$(gcloud compute instances describe "$BLUE_VM" --zone="$ZONE" --format='get(networkInterfaces[0].networkIP)')
export GREEN_INTERNAL_IP=$(gcloud compute instances describe "$GREEN_VM" --zone="$ZONE" --format='get(networkInterfaces[0].networkIP)')

echo
echo "BLUE_EXTERNAL_IP  = $BLUE_EXTERNAL_IP"
echo "GREEN_EXTERNAL_IP = $GREEN_EXTERNAL_IP"
echo "BLUE_INTERNAL_IP  = $BLUE_INTERNAL_IP"
echo "GREEN_INTERNAL_IP = $GREEN_INTERNAL_IP"

# Wait until nginx on the blue server is up (startup script takes a while)
echo
echo "Waiting for nginx on the blue server to come up (up to ~7 minutes)..."
for i in $(seq 1 42); do
  if curl -s -m 3 "http://$BLUE_EXTERNAL_IP" | grep -q "blue server"; then
    echo "Blue server is ready."
    break
  fi
  echo "  attempt $i/42 - not ready yet, retrying in 10 seconds..."
  sleep 10
done

echo
echo "--- External HTTP test: BLUE (should succeed) ---"
curl -m 3 "http://$BLUE_EXTERNAL_IP"

echo
echo "--- External HTTP test: GREEN (should TIME OUT - no web-server tag) ---"
curl -m 3 "http://$GREEN_EXTERNAL_IP" || echo "(Timed out / blocked as expected)"

echo
echo "--- Internal HTTP tests from test-vm (both should succeed) ---"
# The first SSH can take a little time while keys propagate - retry a few times
for i in $(seq 1 6); do
  if gcloud compute ssh "$TEST_VM" --zone="$ZONE" --quiet \
       --command="curl -s -m 5 http://$BLUE_INTERNAL_IP" 2>/dev/null | grep -q "blue server"; then
    break
  fi
  echo "  SSH/blue attempt $i/6 not ready, retrying in 15 seconds..."
  sleep 15
done
gcloud compute ssh "$TEST_VM" --zone="$ZONE" --quiet --command="curl -s -m 5 http://$BLUE_INTERNAL_IP"

for i in $(seq 1 12); do
  if gcloud compute ssh "$TEST_VM" --zone="$ZONE" --quiet \
       --command="curl -s -m 5 http://$GREEN_INTERNAL_IP" 2>/dev/null | grep -q "green server"; then
    break
  fi
  echo "  green attempt $i/12 not ready, retrying in 10 seconds..."
  sleep 10
done
gcloud compute ssh "$TEST_VM" --zone="$ZONE" --quiet --command="curl -s -m 5 http://$GREEN_INTERNAL_IP"

echo
echo "=== Tasks 1 and 2 are complete. ==="
pause "Go to the lab page and click 'Check my progress' for Tasks 1 and 2 NOW (the firewall rule is deleted later in Task 3)."

#---------------------------------------------------------------------
# TASK 3. Explore the Network Admin and Security Admin roles
#---------------------------------------------------------------------
echo
echo ">>> TASK 3: Network Admin and Security Admin roles"

# Confirm the pre-created service account exists (create it only if missing)
if gcloud iam service-accounts describe "$SA_EMAIL" >/dev/null 2>&1; then
  echo "Service account found: $SA_EMAIL"
else
  echo "Service account not found - creating it."
  gcloud iam service-accounts create "$SA_NAME" --display-name="$SA_NAME"
fi

# Grant Compute Network Admin
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:${SA_EMAIL}" \
  --role="roles/compute.networkAdmin" \
  --condition=None --quiet >/dev/null
echo "Granted roles/compute.networkAdmin to $SA_EMAIL"

pause "Click 'Check my progress' for the Network-admin service account task NOW."

# Create the key and activate the service account
# NOTE: Downloading keys is for this lab only. In production, prefer
# service account impersonation or Workload Identity Federation.
rm -f "$KEY_FILE"
gcloud iam service-accounts keys create "$KEY_FILE" --iam-account="$SA_EMAIL"
gcloud auth activate-service-account --key-file="$KEY_FILE"

echo "Waiting 30 seconds for the IAM role to propagate..."
sleep 30

echo
echo "--- Network Admin: LIST firewall rules (should succeed) ---"
for i in $(seq 1 6); do
  if gcloud compute firewall-rules list --project="$PROJECT_ID"; then
    break
  fi
  echo "  list attempt $i/6 failed, retrying in 15 seconds..."
  sleep 15
done

echo
echo "--- Network Admin: DELETE firewall rule (should FAIL - permission denied) ---"
if gcloud compute firewall-rules delete "$FIREWALL_RULE" --project="$PROJECT_ID" --quiet; then
  echo "WARNING: The delete unexpectedly succeeded (IAM may still be propagating)."
else
  echo "(Permission error as expected - Network Admin cannot modify or delete firewall rules.)"
fi

# Switch back to the student account to change the role
echo
echo "Switching back to the student account to change the role..."
gcloud config set account "$STUDENT_ACCOUNT" --quiet

gcloud projects remove-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:${SA_EMAIL}" \
  --role="roles/compute.networkAdmin" \
  --condition=None --quiet >/dev/null

gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:${SA_EMAIL}" \
  --role="roles/compute.securityAdmin" \
  --condition=None --quiet >/dev/null
echo "Changed role of $SA_EMAIL to roles/compute.securityAdmin"

# Re-activate the service account and retry the delete
gcloud config set account "$SA_EMAIL" --quiet

echo
echo "--- Security Admin: DELETE firewall rule (should succeed) ---"
DELETED="no"
for i in $(seq 1 10); do
  if gcloud compute firewall-rules delete "$FIREWALL_RULE" --project="$PROJECT_ID" --quiet; then
    DELETED="yes"
    break
  fi
  echo "  delete attempt $i/10 failed (IAM propagation?), retrying in 15 seconds..."
  sleep 15
done
echo "Firewall rule deleted: $DELETED"

# Switch back to the student credentials and verify
echo
echo "Switching back to the student account..."
gcloud config set account "$STUDENT_ACCOUNT" --quiet

echo
echo "--- Verify: external HTTP to BLUE after rule deletion (should TIME OUT) ---"
sleep 10
curl -m 3 "http://$BLUE_EXTERNAL_IP" || echo "(Connection timed out - external HTTP access is blocked, as expected.)"

# Housekeeping: remove the downloaded key and the SA's local credentials
gcloud auth revoke "$SA_EMAIL" --quiet 2>/dev/null
rm -f "$KEY_FILE" /tmp/startup-blue.sh /tmp/startup-green.sh

echo
echo "=============================================="
echo " Congratulations! GSP213 completed via CLI."
echo "=============================================="



#!/bin/bash

# GSP213 - Create the tagged firewall rule
# Task 2 only

PROJECT_ID=$(gcloud config get-value project)
NETWORK="default"
FIREWALL_RULE="allow-http-web-server"
NETWORK_TAG="web-server"

echo "Project: $PROJECT_ID"
echo "Creating tagged firewall rule..."

# Create the firewall rule if it does not already exist
if gcloud compute firewall-rules describe "$FIREWALL_RULE" \
    --project="$PROJECT_ID" >/dev/null 2>&1; then

    echo "Firewall rule already exists."

else

    gcloud compute firewall-rules create "$FIREWALL_RULE" \
        --project="$PROJECT_ID" \
        --network="$NETWORK" \
        --direction=INGRESS \
        --priority=1000 \
        --action=ALLOW \
        --rules=tcp:80,icmp \
        --source-ranges=0.0.0.0/0 \
        --target-tags="$NETWORK_TAG"

fi

# Verify firewall rule configuration
echo
echo "Verifying firewall rule..."

gcloud compute firewall-rules describe "$FIREWALL_RULE" \
    --project="$PROJECT_ID" \
    --format="yaml(name,network,direction,allowed,sourceRanges,targetTags)"

echo
echo "Tagged firewall rule creation completed."