echo
#Pub/Sub Python

#!/usr/bin/env bash
set -euo pipefail

#gcloud auth login
export PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)
export ZONE=$(gcloud compute project-info describe \
  --format="value(commonInstanceMetadata.items[google-compute-default-zone])")
export REGION=${ZONE%-*}
gcloud config set project $PROJECT_ID
gcloud config set compute/region $REGION
gcloud config set compute/zone $ZONE

python3 -m venv venv
source venv/bin/activate

pip install --upgrade google-cloud-pubsub
git clone https://github.com/googleapis/python-pubsub.git
cd python-pubsub/samples/snippets

python publisher.py $GOOGLE_CLOUD_PROJECT create MyTopic
python publisher.py $GOOGLE_CLOUD_PROJECT list

python subscriber.py $GOOGLE_CLOUD_PROJECT create MyTopic MySub
python subscriber.py $GOOGLE_CLOUD_PROJECT list-in-project

gcloud pubsub topics publish MyTopic --message "Hello"
gcloud pubsub topics publish MyTopic --message "Publisher's name is Student"
gcloud pubsub topics publish MyTopic --message "Publisher likes to eat Pizza"
gcloud pubsub topics publish MyTopic --message "Publisher thinks Pub/Sub is awesome"

python subscriber.py $GOOGLE_CLOUD_PROJECT receive MySub