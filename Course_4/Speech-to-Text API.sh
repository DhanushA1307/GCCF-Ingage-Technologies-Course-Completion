# =============================================================================
# =============================================================================
# Speech-to-Text API
# =============================================================================
# =============================================================================
echo
#gcloud auth login --no-launch-browser
read -p "Enter Project ID: " PROJECT_ID
export PROJECT_ID
#export PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)
export ZONE=$(gcloud compute project-info describe \
  --format="value(commonInstanceMetadata.items[google-compute-default-zone])")
export REGION=${ZONE%-*}

gcloud config set project $PROJECT_ID
gcloud config set compute/region $REGION
gcloud config set compute/zone $ZONE


read -rsp "Enter your cloud to speech API key [apply through 'Navigation menu > APIs & services >Credentials> '+ Create credentials' >select API key>Cloud Speech-to-Text API']: " API_KEY
export ${API_KEY}

cat << 'EOF' > request.json
{
    "config": {
      "encoding": "FLAC",
      "languageCode": "en-US"
     },
     "audio": {
       "uri": "gs://cloud-samples-tests/speech/brooklyn.flac"
     }
}
EOF

curl -s -X POST -H "Content-Type: application/json" --data-binary @request.json "https://speech.googleapis.com/v1/speech:recognize?key=${API_KEY}" > result.json

gcloud storage cp result.json gs://${PROJECT_ID}-speech/