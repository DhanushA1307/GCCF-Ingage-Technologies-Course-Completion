echo
gcloud auth login
export GOOGLE_CLOUD_PROJECT=$(gcloud config get-value project 2>/dev/null)
#export ZONE=$(gcloud compute project-info describe --format="value(commonInstanceMetadata.items[google-compute-default-zone])")
#export REGION=${ZONE%-*}

gcloud config set project $GOOGLE_CLOUD_PROJECT
#gcloud config set region $REGION
#gcloud config set zone $ZONE

gcloud iam service-accounts list --filter="email:my-natlang-sa@"

gcloud iam service-accounts keys create ~/key.json \
  --iam-account my-natlang-sa@${GOOGLE_CLOUD_PROJECT}.iam.gserviceaccount.com

export GOOGLE_APPLICATION_CREDENTIALS="$HOME/key.json"

gcloud ml language analyze-entities --content="Michelangelo Caravaggio, Italian painter, is known for 'The Calling of Saint Matthew'." > result.json

gcloud storage cp result.json gs://${GOOGLE_CLOUD_PROJECT}-nlp/