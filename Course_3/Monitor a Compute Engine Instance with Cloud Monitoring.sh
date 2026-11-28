#!/bin/bash
# =============================================================================
# GSP089 - Monitor a Compute Engine Instance with Cloud Monitoring
# All-in-one CLI script (run in Cloud Shell)
# Usage:  bash gsp089_monitoring.sh
# =============================================================================

# ---------------------------- INPUT VARIABLES --------------------------------
# Press Enter to accept the default shown in [brackets].
echo
gcloud auth login --no-launch-browser

export PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)

export ZONE=$(gcloud compute project-info describe \
  --format="value(commonInstanceMetadata.items[google-compute-default-zone])")

export REGION=${ZONE%-*}

 export EMAIL="$(gcloud config get-value account 2>/dev/null)"

#read -p "Enter PROJECT_ID [${DEFAULT_PROJECT_ID}]: " PROJECT_ID
#read -p "Enter ZONE       [us-east1-c]: " ZONE
#read -p "Enter REGION     [us-east1]: " REGION
#read -p "Enter your EMAIL for alert notifications (optional): " EMAIL

#export PROJECT_ID=${PROJECT_ID:-$DEFAULT_PROJECT_ID}
#export ZONE=${ZONE:-us-east1-c}
#export REGION=${REGION:-us-east1}
#export EMAIL=${EMAIL:-}

export VM_NAME="lamp-1-vm"
export UPTIME_TITLE="Lamp Uptime Check"
export ALERT_NAME="Inbound Traffic Alert"
export DASHBOARD_NAME="Cloud Monitoring LAMP Qwik Start Dashboard"
echo
echo "PROJECT_ID = $PROJECT_ID"
echo "ZONE       = $ZONE"
echo "REGION     = $REGION"
echo "EMAIL = $EMAIL"
echo
# ---------------------------- SET DEFAULTS -----------------------------------
gcloud config set project "$PROJECT_ID"
gcloud config set compute/zone "$ZONE"
gcloud config set compute/region "$REGION"

gcloud services enable compute.googleapis.com monitoring.googleapis.com \
  logging.googleapis.com --project="$PROJECT_ID"

# ---------------------------- TASK 1: CREATE VM ------------------------------
echo ">>> Task 1: Creating Compute Engine instance..."

# "Allow HTTP traffic" firewall rule (created only if missing)
gcloud compute firewall-rules describe default-allow-http --project="$PROJECT_ID" >/dev/null 2>&1 || \
gcloud compute firewall-rules create default-allow-http \
  --project="$PROJECT_ID" \
  --network=default \
  --direction=INGRESS \
  --action=ALLOW \
  --rules=tcp:80 \
  --source-ranges=0.0.0.0/0 \
  --target-tags=http-server

gcloud compute instances create "$VM_NAME" \
  --project="$PROJECT_ID" \
  --zone="$ZONE" \
  --machine-type=e2-medium \
  --image-family=debian-12 \
  --image-project=debian-cloud \
  --tags=http-server

echo "Waiting 60 seconds for the VM to boot..."
sleep 60

# ---------------------- TASK 2: APACHE2 + PHP ON VM --------------------------
echo ">>> Task 2: Installing Apache2 and PHP..."
gcloud compute ssh "$VM_NAME" --zone="$ZONE" --project="$PROJECT_ID" --quiet \
  --command="sudo apt-get update && sudo DEBIAN_FRONTEND=noninteractive apt-get install -y apache2 php && sudo service apache2 restart"

EXTERNAL_IP=$(gcloud compute instances describe "$VM_NAME" --zone="$ZONE" \
  --project="$PROJECT_ID" --format='get(networkInterfaces[0].accessConfigs[0].natIP)')
export EXTERNAL_IP
echo "External IP: $EXTERNAL_IP"

echo "Checking the Apache2 default page..."
curl -s -o /dev/null -w "HTTP response code: %{http_code}\n" "http://$EXTERNAL_IP"

# ---------------------- INSTALL THE OPS AGENT --------------------------------
echo ">>> Installing Google Cloud Ops Agent..."
gcloud compute ssh "$VM_NAME" --zone="$ZONE" --project="$PROJECT_ID" --quiet \
  --command="curl -sSO https://dl.google.com/cloudagents/add-google-cloud-ops-agent-repo.sh && sudo bash add-google-cloud-ops-agent-repo.sh --also-install"

echo "Verifying Ops Agent status..."
gcloud compute ssh "$VM_NAME" --zone="$ZONE" --project="$PROJECT_ID" --quiet \
  --command="sudo systemctl status google-cloud-ops-agent'*' --no-pager | head -n 20"

# ---------------------- TASK 3: UPTIME CHECK ---------------------------------
echo ">>> Task 3: Creating uptime check..."
ACCESS_TOKEN=$(gcloud auth print-access-token)

cat > uptime_check.json <<EOF
{
  "displayName": "$UPTIME_TITLE",
  "monitoredResource": {
    "type": "uptime_url",
    "labels": {
      "project_id": "$PROJECT_ID",
      "host": "$EXTERNAL_IP"
    }
  },
  "httpCheck": {
    "requestMethod": "GET",
    "path": "/",
    "port": 80,
    "useSsl": false,
    "validateSsl": false
  },
  "period": "60s",
  "timeout": "10s"
}
EOF

curl -s -X POST \
  -H "Authorization: Bearer $ACCESS_TOKEN" \
  -H "Content-Type: application/json" \
  -d @uptime_check.json \
  "https://monitoring.googleapis.com/v3/projects/$PROJECT_ID/uptimeCheckConfigs"
echo

# ---------------------- TASK 4: ALERTING POLICY ------------------------------
echo ">>> Task 4: Creating alerting policy..."

CHANNEL_ARG=""
if [ -n "$EMAIL" ]; then
  CHANNEL_ID=$(gcloud beta monitoring channels create \
    --display-name="Lab Email Channel" \
    --type=email \
    --channel-labels=email_address="$EMAIL" \
    --project="$PROJECT_ID" \
    --format='value(name)')
  echo "Notification channel: $CHANNEL_ID"
  CHANNEL_ARG="\"notificationChannels\": [\"$CHANNEL_ID\"],"
fi

cat > alert_policy.json <<EOF
{
  "displayName": "$ALERT_NAME",
  "documentation": {
    "content": "Inbound network traffic on $VM_NAME has crossed the threshold of 500.",
    "mimeType": "text/markdown"
  },
  "combiner": "OR",
  $CHANNEL_ARG
  "conditions": [
    {
      "displayName": "VM Instance - Network traffic (agent)",
      "conditionThreshold": {
        "filter": "resource.type = \"gce_instance\" AND metric.type = \"agent.googleapis.com/interface/traffic\"",
        "aggregations": [
          {
            "alignmentPeriod": "60s",
            "perSeriesAligner": "ALIGN_RATE"
          }
        ],
        "comparison": "COMPARISON_GT",
        "thresholdValue": 500,
        "duration": "60s",
        "trigger": { "count": 1 }
      }
    }
  ]
}
EOF

gcloud alpha monitoring policies create \
  --policy-from-file=alert_policy.json \
  --project="$PROJECT_ID" 2>/dev/null || \
gcloud monitoring policies create \
  --policy-from-file=alert_policy.json \
  --project="$PROJECT_ID"

# ---------------------- TASK 5: DASHBOARD & CHARTS ---------------------------
echo ">>> Task 5: Creating dashboard with charts..."

cat > dashboard.json <<EOF
{
  "displayName": "$DASHBOARD_NAME",
  "gridLayout": {
    "columns": "2",
    "widgets": [
      {
        "title": "CPU Load",
        "xyChart": {
          "dataSets": [
            {
              "plotType": "LINE",
              "timeSeriesQuery": {
                "timeSeriesFilter": {
                  "filter": "metric.type=\"agent.googleapis.com/cpu/load_1m\" resource.type=\"gce_instance\"",
                  "aggregation": {
                    "alignmentPeriod": "60s",
                    "perSeriesAligner": "ALIGN_MEAN"
                  }
                }
              }
            }
          ]
        }
      },
      {
        "title": "Received Packets",
        "xyChart": {
          "dataSets": [
            {
              "plotType": "LINE",
              "timeSeriesQuery": {
                "timeSeriesFilter": {
                  "filter": "metric.type=\"compute.googleapis.com/instance/network/received_packets_count\" resource.type=\"gce_instance\"",
                  "aggregation": {
                    "alignmentPeriod": "60s",
                    "perSeriesAligner": "ALIGN_RATE"
                  }
                }
              }
            }
          ]
        }
      }
    ]
  }
}
EOF

gcloud monitoring dashboards create \
  --config-from-file=dashboard.json \
  --project="$PROJECT_ID"

# ---------------------- TASK 6: VIEW LOGS ------------------------------------
echo ">>> Task 6: Viewing logs for $VM_NAME..."
INSTANCE_ID=$(gcloud compute instances describe "$VM_NAME" --zone="$ZONE" \
  --project="$PROJECT_ID" --format='value(id)')

gcloud logging read \
  "resource.type=\"gce_instance\" AND resource.labels.instance_id=\"$INSTANCE_ID\"" \
  --project="$PROJECT_ID" --limit=10 --format="table(timestamp, logName, severity)"

echo "Stopping the VM..."
gcloud compute instances stop "$VM_NAME" --zone="$ZONE" --project="$PROJECT_ID"

echo "Starting the VM..."
gcloud compute instances start "$VM_NAME" --zone="$ZONE" --project="$PROJECT_ID"

echo "Logs after stop/start:"
gcloud logging read \
  "resource.type=\"gce_instance\" AND resource.labels.instance_id=\"$INSTANCE_ID\" AND protoPayload.methodName:(\"compute.instances.stop\" OR \"compute.instances.start\")" \
  --project="$PROJECT_ID" --limit=10 \
  --format="table(timestamp, protoPayload.methodName)"

# ---------------------- TASK 7: UPTIME & ALERT RESULTS -----------------------
echo ">>> Task 7: Checking uptime check and alerts..."
echo "Waiting 3 minutes for uptime check regions to become active..."
sleep 180

gcloud monitoring uptime list-configs --project="$PROJECT_ID" \
  --format="table(displayName, name)" 2>/dev/null || \
curl -s -H "Authorization: Bearer $(gcloud auth print-access-token)" \
  "https://monitoring.googleapis.com/v3/projects/$PROJECT_ID/uptimeCheckConfigs"

echo "Alerting policies:"
gcloud alpha monitoring policies list --project="$PROJECT_ID" \
  --format="table(displayName, enabled)" 2>/dev/null || \
gcloud monitoring policies list --project="$PROJECT_ID" \
  --format="table(displayName, enabled)"

# ---------------------- OPTIONAL: STOP EMAIL ALERTS --------------------------
# Uncomment to remove the email notification after the lab is complete:
# POLICY_ID=$(gcloud alpha monitoring policies list --project="$PROJECT_ID" \
#   --filter="displayName='$ALERT_NAME'" --format='value(name)')
# gcloud alpha monitoring policies update "$POLICY_ID" --clear-notification-channels

echo "=============================================================="
echo " Lab completed: VM monitored, uptime check, alert policy,"
echo " dashboard and logs configured successfully."
echo "=============================================================="