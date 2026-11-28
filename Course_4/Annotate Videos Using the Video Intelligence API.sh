echo
#!/bin/bash
# =============================================================================
# GSP154 - Annotate Videos Using the Video Intelligence API
# All-in-one CLI script for Google Cloud Shell
# =============================================================================
# Usage:
#   chmod +x gsp154_video_intelligence.sh
#   ./gsp154_video_intelligence.sh
# =============================================================================

set -uo pipefail

# ---------- Colours ----------
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; CYAN='\033[0;36m'; NC='\033[0m'
info()  { echo -e "${CYAN}[INFO]${NC} $*"; }
ok()    { echo -e "${GREEN}[ OK ]${NC} $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
fail()  { echo -e "${RED}[FAIL]${NC} $*"; exit 1; }

# =============================================================================
# 0. INPUT SECTION  (press Enter to accept the detected default)
# =============================================================================
#DEFAULT_PROJECT_ID="$(gcloud config get-value project 2>/dev/null)"
#DEFAULT_ZONE="$(gcloud config get-value compute/zone 2>/dev/null)"

#echo "-----------------------------------------------------------------"
#echo " Kindly provide the values below (press Enter to use the default)"
#echo "-----------------------------------------------------------------"
#read -rp "PROJECT_ID [${DEFAULT_PROJECT_ID}]: " PROJECT_ID
#PROJECT_ID="${PROJECT_ID:-$DEFAULT_PROJECT_ID}"

#read -rp "LOCATION   [leave blank = API default, e.g. asia-east1 / us-east1 / europe-west1]: " LOCATION
#LOCATION="${LOCATION:-}"

#read -rp "ZONE       [${DEFAULT_ZONE:-not set}] (not required by this lab): " ZONE
#ZONE="${ZONE:-$DEFAULT_ZONE}"

gcloud auth login --no-launch-browser
export PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)
export ZONE=$(gcloud compute project-info describe \
  --format="value(commonInstanceMetadata.items[google-compute-default-zone])")

export LOCATION=${ZONE%-*}
gcloud config set project $PROJECT_ID
gcloud config set compute/region $LOCATION
gcloud config set compute/zone $ZONE


[[ -z "${PROJECT_ID}" ]] && fail "PROJECT_ID is empty. Please set it and re-run."

# ---------- Fixed variables derived from the lab ----------
SERVICE_ACCOUNT_NAME="quickstart"
SERVICE_ACCOUNT_EMAIL="${SERVICE_ACCOUNT_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
KEY_FILE="key.json"
REQUEST_FILE="request.json"
INPUT_URI="gs://spls/gsp154/video/train.mp4"
FEATURE="LABEL_DETECTION"
API_ENDPOINT="https://videointelligence.googleapis.com/v1"
MAX_POLL_ATTEMPTS=130
POLL_INTERVAL=10

echo
info "PROJECT_ID           : ${PROJECT_ID}"
info "LOCATION             : ${LOCATION:-<API default>}"
info "ZONE                 : ${ZONE:-<not set>}"
info "SERVICE_ACCOUNT_EMAIL: ${SERVICE_ACCOUNT_EMAIL}"
echo

# Set project (and zone only if provided) for this Cloud Shell session
gcloud config set project "${PROJECT_ID}" >/dev/null 2>&1
[[ -n "${ZONE}" ]] && gcloud config set compute/zone "${ZONE}" >/dev/null 2>&1

# =============================================================================
# TASK 1. SET UP AUTHORIZATION
# =============================================================================
echo "================ TASK 1: Set up authorization ================"

info "Verifying the pre-created quickstart service account..."
gcloud iam service-accounts list --filter="email:quickstart@*" \
  || fail "Unable to list service accounts."

info "Creating service account key file (${KEY_FILE})..."
gcloud iam service-accounts keys create "${KEY_FILE}" \
  --iam-account "${SERVICE_ACCOUNT_EMAIL}" \
  || fail "Key creation failed. Please check the service account exists."
ok "Key file created: ${KEY_FILE}"

info "Activating the service account..."
gcloud auth activate-service-account --key-file "${KEY_FILE}" \
  || fail "Service account activation failed."

info "Obtaining an access token..."
ACCESS_TOKEN="$(gcloud auth print-access-token)"
[[ -z "${ACCESS_TOKEN}" ]] && fail "Could not obtain an access token."
ok "Access token obtained (not printed here for security)."
echo "  -> To view it manually, run: gcloud auth print-access-token"

# =============================================================================
# TASK 2. MAKE AN ANNOTATE VIDEO REQUEST
# =============================================================================
echo
echo "================ TASK 2: Annotate video request ================"

info "Creating ${REQUEST_FILE}..."
if [[ -n "${LOCATION}" ]]; then
cat > "${REQUEST_FILE}" <<EOF
{
   "inputUri":"${INPUT_URI}",
   "features": [
       "${FEATURE}"
   ],
   "locationId": "${LOCATION}"
}
EOF
else
cat > "${REQUEST_FILE}" <<EOF
{
   "inputUri":"${INPUT_URI}",
   "features": [
       "${FEATURE}"
   ]
}
EOF
fi
cat "${REQUEST_FILE}"

info "Sending videos:annotate request..."
ANNOTATE_RESPONSE="$(curl -s -H 'Content-Type: application/json' \
    -H "Authorization: Bearer $(gcloud auth print-access-token)" \
    "${API_ENDPOINT}/videos:annotate" \
    -d @"${REQUEST_FILE}")"

echo "${ANNOTATE_RESPONSE}"

# ---------- Extract PROJECTS / LOCATIONS / OPERATION_NAME from the response ----------
OPERATION_FULL_NAME="$(echo "${ANNOTATE_RESPONSE}" | grep -o '"name": *"[^"]*"' | head -1 | sed 's/.*: *"\(.*\)"/\1/')"
[[ -z "${OPERATION_FULL_NAME}" ]] && fail "Operation name not found. Check the response above for errors."

# Format: projects/<PROJECTS>/locations/<LOCATIONS>/operations/<OPERATION_NAME>
PROJECTS="$(echo "${OPERATION_FULL_NAME}"       | awk -F'/' '{print $2}')"
OP_LOCATION="$(echo "${OPERATION_FULL_NAME}"    | awk -F'/' '{print $4}')"
OPERATION_NAME="$(echo "${OPERATION_FULL_NAME}" | awk -F'/' '{print $6}')"

ok "Operation created."
info "PROJECTS       : ${PROJECTS}"
info "LOCATIONS      : ${OP_LOCATION}"
info "OPERATION_NAME : ${OPERATION_NAME}"

# ---------- Poll the operation until done ----------
OPERATION_URL="${API_ENDPOINT}/projects/${PROJECTS}/locations/${OP_LOCATION}/operations/${OPERATION_NAME}"
RESULT_FILE="annotation_result.json"
DONE="false"

info "Checking operation status (typically takes about a minute)..."
for ((i=1; i<=MAX_POLL_ATTEMPTS; i++)); do
  curl -s -H 'Content-Type: application/json' \
      -H "Authorization: Bearer $(gcloud auth print-access-token)" \
      "${OPERATION_URL}" > "${RESULT_FILE}"

  if grep -q '"done": *true' "${RESULT_FILE}"; then
    DONE="true"
    break
  fi
  echo "  Attempt ${i}/${MAX_POLL_ATTEMPTS}: still processing... retrying in ${POLL_INTERVAL}s"
  sleep "${POLL_INTERVAL}"
done

if [[ "${DONE}" == "true" ]]; then
  ok "Operation completed. Annotated results:"
  echo "-----------------------------------------------------------------"
  cat "${RESULT_FILE}"
  echo "-----------------------------------------------------------------"
  ok "Results also saved to: ${RESULT_FILE}"
else
  warn "Operation not finished within the wait time. Re-run this command later:"
  echo "curl -s -H 'Content-Type: application/json' \\"
  echo "  -H \"Authorization: Bearer \$(gcloud auth print-access-token)\" \\"
  echo "  '${OPERATION_URL}'"
fi

echo
ok "Congratulations! You sent an annotate video request to the Video Intelligence API."
echo "Now click 'Check my progress' for both tasks in the lab page."


--------------------------------------------------=--------------------------------------------------=---------------------------------------------------

#gcloud auth login --no-launch-browser
#export PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)

#export PROJECT_ID=$(gcloud config get-value project)

gcloud iam service-accounts create quickstart

gcloud iam service-accounts keys create key.json \
    --iam-account quickstart@${PROJECT_ID}.iam.gserviceaccount.com


gcloud auth activate-service-account --key-file key.json

gcloud auth print-access-token

cat > request.json <<EOF
{
   "inputUri":"gs://spls/gsp154/video/train.mp4",
   "features": [
       "LABEL_DETECTION"
   ]
}
EOF


curl -s -H 'Content-Type: application/json' \
    -H "Authorization: Bearer $(gcloud auth print-access-token)" \
    'https://videointelligence.googleapis.com/v1/videos:annotate' \
    -d @request.json > operation.json


cat operation.json

OPERATION_NAME=$(jq -r '.name' operation.json)

curl -s -H 'Content-Type: application/json' \
    -H "Authorization: Bearer $(gcloud auth print-access-token)" \
    "https://videointelligence.googleapis.com/v1/${OPERATION_NAME}"

echo "wait for 1st 35 seconds"

sleep 35  

curl -s -H 'Content-Type: application/json' \
    -H "Authorization: Bearer $(gcloud auth print-access-token)" \
    "https://videointelligence.googleapis.com/v1/${OPERATION_NAME}"

echo "wait for 2nd 35 seconds, after that you may close the terminal"

sleep 35

#(Note: If "done": true is not visible immediately in the response, wait 30 seconds and re-run step 4 to fetch the complete video annotation results).

==============================================================================================

#!/bin/bash

#gcloud auth login --no-launch-browser
# export PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)
# export ZONE=$(gcloud compute project-info describe \
#   --format="value(commonInstanceMetadata.items[google-compute-default-zone])")

# export LOCATION=${ZONE%-*}
# gcloud config set project $PROJECT_ID
# gcloud config set compute/region $LOCATION
# gcloud config set compute/zone $ZONE


[[ -z "${PROJECT_ID}" ]] && fail "PROJECT_ID is empty. Please set it and re-run."


# Task 1: Set up authorization
gcloud iam service-accounts list --filter="email:quickstart@*"

# Get the project ID automatically (no prompt needed in Cloud Shell)
#export PROJECT_ID=$(gcloud config get-value project)

gcloud iam service-accounts keys create key.json \
  --iam-account quickstart@${PROJECT_ID}.iam.gserviceaccount.com

gcloud auth activate-service-account --key-file key.json

gcloud auth print-access-token

# Task 2: Make an annotate video request
cat > request.json <<EOF
{
   "inputUri":"gs://spls/gsp154/video/train.mp4",
   "features": [
       "LABEL_DETECTION"
   ]
}
EOF

# Send the request and capture the operation name from the response
RESPONSE=$(curl -s -H 'Content-Type: application/json' \
    -H "Authorization: Bearer $(gcloud auth print-access-token)" \
    'https://videointelligence.googleapis.com/v1/videos:annotate' \
    -d @request.json)

echo "$RESPONSE"

# Extract "projects/.../locations/.../operations/..." from the response
OPERATION_NAME=$(echo "$RESPONSE" | grep '"name"' | sed -E 's/.*"name": *"([^"]+)".*/\1/')
echo "Operation: $OPERATION_NAME"

# Poll the operation until it is done
while true; do
  RESULT=$(curl -s -H 'Content-Type: application/json' \
      -H "Authorization: Bearer $(gcloud auth print-access-token)" \
      "https://videointelligence.googleapis.com/v1/${OPERATION_NAME}")

  if echo "$RESULT" | grep -q '"done": true'; then
    echo "$RESULT"
    break
  fi
  echo "Still processing... checking again in 15 seconds"
  sleep 15
done