echo
#!/bin/bash
# ==========================================================
# GSP064 - Manage Access Control with IAM (CLI version)
# Run this in Cloud Shell signed in as USERNAME 1 (Owner)
# ==========================================================

# ---------- Inputs ----------
#read -p "Enter PROJECT_ID  (e.g. qwiklabs-gcp-xx-xxxxxxxx): " PROJECT_ID
#ZONE=${ZONE:-us-central1-a}
#REGION=${ZONE%-*}
#read -p "Enter LOCATION    (bucket multi-region, default US): " LOCATION
#read -p "Enter ZONE        (default us-central1-a): " ZONE

gcloud auth login
export PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)
export ZONE=$(gcloud compute project-info describe \
  --format="value(commonInstanceMetadata.items[google-compute-default-zone])")
export REGION=${ZONE%-*}

export USERNAME_1="$(gcloud config get-value account 2>/dev/null)"

gcloud config set project $PROJECT_ID
gcloud config set compute/region $REGION
gcloud config set compute/zone $ZONE

#read -p "Enter USERNAME_1  (Owner email): " USERNAME_1
read -p "Enter USERNAME_2  (Viewer email): " USERNAME_2

LOCATION="US"
BUCKET_NAME="${PROJECT_ID}-iam-bucket"

echo "-----------------------------------------"
echo "PROJECT_ID : $PROJECT_ID"
echo "USERNAME_1 : $USERNAME_1"
echo "USERNAME_2 : $USERNAME_2"
echo "LOCATION   : $LOCATION"
echo "ZONE       : $ZONE  (REGION: $REGION)"
echo "BUCKET     : gs://$BUCKET_NAME"
echo "-----------------------------------------"

# ---------- Set project config ----------
#gcloud config set project "$PROJECT_ID"
#gcloud config set compute/zone "$ZONE"
#gcloud config set compute/region "$REGION"

# ---------- Task 1: Explore IAM roles ----------
echo ">>> Task 1: Current project IAM policy (roles of both users)"
gcloud projects get-iam-policy "$PROJECT_ID" \
  --flatten="bindings[].members" \
  --format="table(bindings.role, bindings.members)" \
  --filter="bindings.members:user:"

echo ">>> Basic role permissions (Viewer) - first 10 shown"
gcloud iam roles describe roles/viewer --format="value(includedPermissions)" | tr ';' '\n' | head -10

# ---------- Task 2: Create bucket and upload sample file ----------
echo ">>> Task 2: Creating bucket and uploading sample.txt"
gcloud storage buckets create "gs://$BUCKET_NAME" \
  --project="$PROJECT_ID" \
  --location="$LOCATION" \
  --public-access-prevention

echo "This is a sample file for the IAM lab." > sample.txt
gcloud storage cp sample.txt "gs://$BUCKET_NAME/sample.txt"

echo ">>> Bucket contents:"
gcloud storage ls "gs://$BUCKET_NAME"

# ---------- Task 3: Remove project access for Username 2 ----------
echo ">>> Task 3: Removing Project Viewer role from $USERNAME_2"
gcloud projects remove-iam-policy-binding "$PROJECT_ID" \
  --member="user:$USERNAME_2" \
  --role="roles/viewer"

echo "Waiting 90 seconds for IAM changes to propagate..."
sleep 90

echo ">>> Username 2 should no longer appear below:"
gcloud projects get-iam-policy "$PROJECT_ID" \
  --flatten="bindings[].members" \
  --format="table(bindings.role, bindings.members)" \
  --filter="bindings.members:user:$USERNAME_2"

# ---------- Task 4: Add Cloud Storage permissions ----------
echo ">>> Task 4: Granting Storage Object Viewer role to $USERNAME_2"
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="user:$USERNAME_2" \
  --role="roles/storage.objectViewer" \
  --condition=None

echo "Waiting 60 seconds for IAM changes to propagate..."
sleep 60

echo ">>> Confirming the new binding:"
gcloud projects get-iam-policy "$PROJECT_ID" \
  --flatten="bindings[].members" \
  --format="table(bindings.role, bindings.members)" \
  --filter="bindings.members:user:$USERNAME_2"

# ---------- Verification (run as Username 2) ----------
echo "============================================================"
echo "VERIFY AS USERNAME 2:"
echo "Open Cloud Shell in the Username 2 browser tab and run:"
echo ""
echo "  gcloud storage ls gs://$BUCKET_NAME"
echo ""
echo "Expected output: gs://$BUCKET_NAME/sample.txt"
echo "(If you see AccessDeniedException, wait a minute and retry.)"
echo "============================================================"