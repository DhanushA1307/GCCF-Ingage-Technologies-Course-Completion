echo
#!/bin/bash
# GSP207 - Build and Run a Dataflow Pipeline Using Python

#gcloud auth login --no-launch-browser
export PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
export ZONE=$(gcloud compute project-info describe \
  --format="value(commonInstanceMetadata.items[google-compute-default-zone])")
export REGION=${ZONE%-*}

export BUCKET_NAME="${PROJECT_ID}-bucket"

# Set default region
gcloud config set project $PROJECT_ID
gcloud config set compute/region $REGION
gcloud config set compute/zone $ZONE


# Re-enable the Dataflow API
gcloud services disable dataflow.googleapis.com --quiet
gcloud services enable dataflow.googleapis.com

# Task 1: bucket (skip if it already exists)
gcloud storage buckets describe gs://$BUCKET_NAME >/dev/null 2>&1 || \
  gcloud storage buckets create gs://$BUCKET_NAME --location=us --public-access-prevention

# Explicit credentials file for the container (one-time interactive step)
ADC="$HOME/.config/gcloud/application_default_credentials.json" [ -f "$ADC" ] || gcloud auth application-default login --no-launch-browser

# Tasks 2-4
docker run -i \
  -v "$ADC":/tmp/adc.json:ro \
  -e GOOGLE_APPLICATION_CREDENTIALS=/tmp/adc.json \
  -e GOOGLE_CLOUD_PROJECT=$PROJECT_ID \
  -e GOOGLE_CLOUD_QUOTA_PROJECT=$PROJECT_ID \
  -e DEVSHELL_PROJECT_ID=$PROJECT_ID \
  -e REGION=$REGION \
  -e BUCKET_NAME=$BUCKET_NAME \
  python:3.12 /bin/bash << 'EOF'
set -e

pip install -q 'apache-beam[gcp]==2.67.0'

# Fail early if credentials don't work
python - <<'PY'
import google.auth
from google.auth.transport.requests import Request
creds, project = google.auth.default()
creds.refresh(Request())
print("Auth OK, project:", project)
PY

BUCKET=gs://$BUCKET_NAME

# Local run (optional, not graded)
python -m apache_beam.examples.wordcount --output local_output.txt || true

# Remote run on Dataflow (this is what gets graded)
python -m apache_beam.examples.wordcount \
  --project $DEVSHELL_PROJECT_ID \
  --runner DataflowRunner \
  --staging_location $BUCKET/staging \
  --temp_location $BUCKET/temp \
  --output $BUCKET/results/output \
  --region $REGION \
  --worker_machine_type=e2-standard-2
EOF
