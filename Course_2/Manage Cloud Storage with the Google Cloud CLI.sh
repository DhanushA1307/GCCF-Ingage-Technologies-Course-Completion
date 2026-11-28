#!/usr/bin/env bash
set -euo pipefail
echo
gcloud auth login
export PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)
export ZONE=$(gcloud compute project-info describe \
  --format="value(commonInstanceMetadata.items[google-compute-default-zone])")
export REGION=${ZONE%-*}
gcloud config set project $PROJECT_ID
gcloud config set compute/region $REGION
gcloud config set compute/zone $ZONE

BUCKET="gs://${PROJECT_ID}"
IMAGE_URL="https://upload.wikimedia.org/wikipedia/commons/thumb/a/a4/Ada_Lovelace_portrait.jpg/800px-Ada_Lovelace_portrait.jpg"

gcloud storage buckets create "$BUCKET" \
  && curl "$IMAGE_URL" --output ada.jpg \
  && gcloud storage cp ada.jpg "$BUCKET" \
  && rm ada.jpg \
  && gcloud storage cp -r "$BUCKET/ada.jpg" . \
  && gcloud storage cp "$BUCKET/ada.jpg" "$BUCKET/image-folder/" \
  && gcloud storage objects update "$BUCKET/ada.jpg" \
       --add-acl-grant=entity=allUsers,role=READER