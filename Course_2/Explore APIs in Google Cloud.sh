echo
#!/bin/bash
# =====================================================================
# GSP294 - Explore APIs in Google Cloud  (all-in-one Cloud Shell script)
# Run in Cloud Shell:  bash gsp294_all_in_one.sh
# =====================================================================

set -euo pipefail

gcloud auth login
export PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)
export ZONE=$(gcloud compute project-info describe \
  --format="value(commonInstanceMetadata.items[google-compute-default-zone])")
export REGION=${ZONE%-*}
gcloud config set project $PROJECT_ID
gcloud config set compute/region $REGION
gcloud config set compute/zone $ZONE


# ---------- 1. Input variables (press ENTER to accept the default) ----------
#DEFAULT_PROJECT_ID=$(gcloud config get-value project 2>/dev/null)

#read -p "Enter PROJECT_ID [${DEFAULT_PROJECT_ID}]: " PROJECT_ID
#PROJECT_ID=${PROJECT_ID:-$DEFAULT_PROJECT_ID}

#read -p "Enter REGION [us-east4]: " REGION
#REGION=${REGION:-us-east4}

read -p "Enter bucket LOCATION [us]: " LOCATION
LOCATION=${LOCATION:-us}

read -p "Enter STORAGE_CLASS [multi_regional]: " STORAGE_CLASS
STORAGE_CLASS=${STORAGE_CLASS:-multi_regional}

BUCKET_NAME="${PROJECT_ID}-bucket"
OBJECT="$HOME/demo-image.png"

echo "-----------------------------------------"
echo "PROJECT_ID    : $PROJECT_ID"
echo "REGION        : $REGION"
echo "LOCATION      : $LOCATION"
echo "STORAGE_CLASS : $STORAGE_CLASS"
echo "BUCKET_NAME   : $BUCKET_NAME"
echo "-----------------------------------------"

# ---------- 2. Project configuration ----------
gcloud config set project "$PROJECT_ID"
gcloud config set compute/region "$REGION"

# ---------- 3. Task 1: Enable APIs (Fitness API + Cloud Storage JSON API) ----------
gcloud services enable fitness.googleapis.com storage-api.googleapis.com storage.googleapis.com \
  --project "$PROJECT_ID" || echo "Note: API enablement skipped/failed; continuing."

# ---------- 4. Task 2: Create values.json ----------
cat > values.json <<EOF
{  "name": "${BUCKET_NAME}",
   "location": "${LOCATION}",
   "storageClass": "${STORAGE_CLASS}"
}
EOF
echo "values.json created:"
cat values.json

# ---------- 5. Task 3: Authenticate (OAuth2 access token via gcloud) ----------
# Replaces the manual OAuth 2.0 Playground step.
export OAUTH2_TOKEN=$(gcloud auth print-access-token)
export PROJECT_ID

# ---------- 6. Task 4: Create the bucket using the JSON/REST API ----------
curl -s -X POST --data-binary @values.json \
    -H "Authorization: Bearer $OAUTH2_TOKEN" \
    -H "Content-Type: application/json" \
    "https://www.googleapis.com/storage/v1/b?project=$PROJECT_ID"
echo

# ---------- 7. Task 5: Upload a file using the JSON/REST API ----------
# If demo-image.png has not been uploaded to Cloud Shell, a small valid PNG is generated.
if [ ! -f "$OBJECT" ]; then
  if [ -f "$PWD/demo-image.png" ]; then
    OBJECT="$PWD/demo-image.png"
  else
    echo "demo-image.png not found; generating a placeholder PNG."
    echo "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==" | base64 -d > "$OBJECT"
  fi
fi
export OBJECT
export BUCKET_NAME

curl -s -X POST --data-binary @"$OBJECT" \
    -H "Authorization: Bearer $OAUTH2_TOKEN" \
    -H "Content-Type: image/png" \
    "https://www.googleapis.com/upload/storage/v1/b/$BUCKET_NAME/o?uploadType=media&name=demo-image"
echo

# ---------- 8. Verification ----------
echo "Buckets in project:"
gcloud storage ls --project "$PROJECT_ID"
echo "Objects in gs://$BUCKET_NAME :"
gcloud storage ls "gs://$BUCKET_NAME"

echo "Lab tasks completed. Click 'Check my progress' in the lab page."