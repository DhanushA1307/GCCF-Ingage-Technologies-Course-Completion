echo
#Authenticate Users with Identity-Aware Proxy

#!/bin/bash
# Exit immediately if a command exits with a non-zero status
set -e
# ==========================================
# CONFIGURATION VARIABLES
# ==========================================

gcloud auth login
export PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)
export ZONE=$(gcloud compute project-info describe \
  --format="value(commonInstanceMetadata.items[google-compute-default-zone])")
export REGION=${ZONE%-*}
gcloud config set project $PROJECT_ID
gcloud config set compute/region $REGION
gcloud config set compute/zone $ZONE

export SERVICE_NAME="user-auth-lab"
export BUCKET_NAME="${PROJECT_ID}-bucket"

echo "=========================================="
echo "Starting Lab Automation for Project: $PROJECT_ID"
echo "Region: $REGION"
echo "=========================================="

# ==========================================
# SETUP & DOWNLOAD CODE
# ==========================================
echo "--> Downloading and extracting lab code..."
gcloud storage cp gs://${BUCKET_NAME}/user-authentication-with-iap.zip .
unzip -o user-authentication-with-iap.zip
cd user-authentication-with-iap

# ==========================================
# TASK 1: DEPLOY HELLO WORLD & PROTECT WITH IAP
# ==========================================
echo "--> Task 1: Deploying 1-HelloWorld..."
cd 1-HelloWorld

gcloud run deploy ${SERVICE_NAME} \
    --source . \
    --allow-unauthenticated \
    --region=${REGION}

SERVICE_URL=$(gcloud run services describe ${SERVICE_NAME} --region=${REGION} --format='value(status.url)')
echo "Service URL: $SERVICE_URL"

cd ..

# ==========================================
# TASK 2: ACCESS USER IDENTITY INFORMATION
# ==========================================
echo "--> Task 2: Deploying 2-HelloUser..."
cd 2-HelloUser

gcloud run deploy ${SERVICE_NAME} \
    --source . \
    --region=${REGION}

cd ..

# ==========================================
# TASK 3: USE CRYPTOGRAPHIC VERIFICATION
# ==========================================
echo "--> Task 3: Deploying 3-HelloVerifiedUser..."
cd 3-HelloVerifiedUser

# Retrieve the IAP JWT Audience Client ID
echo "--> Retrieving JWT Audience Client ID..."
# Note: Ensure IAP is enabled in the console beforehand if required by the lab step, 
# or fetch the IAP client ID programmatically/via resource settings:
IAP_CLIENT_ID=$(gcloud iap web get-iam-policy --resource-type=cloud-run --service=${SERVICE_NAME} --region=${REGION} --format='value(appEngineClientClienId)' 2>/dev/null || echo "")

if [ -z "$IAP_CLIENT_ID" ]; then
    echo "WARNING: Could not automatically fetch IAP Client ID."
    echo "Please retrieve it manually from the IAP console (Actions -> Get JWT audience code) if needed."
    # Fallback placeholder if not found automatically
    IAP_CLIENT_ID="YOUR_CLIENT_ID"
fi

echo "Deploying with IAP_AUDIENCE..."
gcloud run deploy ${SERVICE_NAME} \
    --source . \
    --set-env-vars IAP_AUDIENCE="${IAP_CLIENT_ID}" \
    --region=${REGION}

# Grant IAP service agent permission to invoke the Cloud Run service
PROJECT_NUMBER=$(gcloud projects describe ${PROJECT_ID} --format='value(projectNumber)')
IAP_SERVICE_ACCOUNT="service-${PROJECT_NUMBER}@gcp-sa-iap.iam.gserviceaccount.com"

echo "--> Granting run.invoker role to IAP service account..."
gcloud run services add-iam-policy-binding ${SERVICE_NAME} \
    --member="serviceAccount:${IAP_SERVICE_ACCOUNT}" \
    --role="roles/run.invoker" \
    --region=${REGION}

cd ..

echo "=========================================="
echo "Lab deployment steps completed successfully!"
echo "You can check your application at: $SERVICE_URL"
echo "=========================================="
