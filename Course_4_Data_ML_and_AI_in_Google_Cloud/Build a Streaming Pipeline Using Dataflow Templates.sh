#Build a Streaming Pipeline Using Dataflow Templates


#!/bin/bash
# ============================================================
# GSP192 - Build a Streaming Pipeline Using Dataflow Templates
# All-in-one CLI script (Tasks 1, 2, 4 and 5)
# ============================================================

# ---------- User inputs ----------
#read -p "Enter PROJECT_ID [${DEFAULT_PROJECT_ID}]: " PROJECT_ID
#PROJECT_ID=${PROJECT_ID:-$DEFAULT_PROJECT_ID}

#read -p "Enter REGION (Dataflow region) [us-east5]: " REGION
#REGION=${REGION:-us-east5}

#read -p "Enter ZONE [us-east5-a]: " ZONE
#ZONE=${ZONE:-us-east5-a}

#gcloud auth login --no-launch-browser
echo
export PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)
export ZONE=$(gcloud compute project-info describe \
  --format="value(commonInstanceMetadata.items[google-compute-default-zone])")
export REGION=${ZONE%-*}

gcloud config set project $PROJECT_ID
gcloud config set compute/region $REGION
gcloud config set compute/zone $ZONE


#read -p "Enter LOCATION (BigQuery / Cloud Storage location) [US]: " LOCATION
export LOCATION="US"
#${LOCATION:-US}

# ---------- Derived variables ----------
BUCKET_NAME="${PROJECT_ID}"
DATASET_NAME="taxirides"
TABLE_NAME="realtime"
JOB_NAME="iotflow"
INPUT_TOPIC="projects/pubsub-public-data/topics/taxirides-realtime"

# ---------- Set config ----------
gcloud config set project "${PROJECT_ID}"
gcloud config set compute/region "${REGION}"
gcloud config set compute/zone "${ZONE}"

echo "-------------------------------------------"
echo "PROJECT_ID : ${PROJECT_ID}"
echo "REGION     : ${REGION}"
echo "ZONE       : ${ZONE}"
echo "LOCATION   : ${LOCATION}"
echo "-------------------------------------------"

# ---------- Task 1: Reset the Dataflow API ----------
echo ">>> Task 1: Disabling and re-enabling the Dataflow API..."
gcloud services disable dataflow.googleapis.com --project "${PROJECT_ID}" --force
gcloud services enable dataflow.googleapis.com --project "${PROJECT_ID}"

# ---------- Task 2: BigQuery dataset, table and Cloud Storage bucket ----------
echo ">>> Task 2: Creating BigQuery dataset..."
bq --location="${LOCATION}" mk "${DATASET_NAME}"

echo ">>> Creating BigQuery table..."
bq mk \
  --time_partitioning_field timestamp \
  --schema ride_id:string,point_idx:integer,latitude:float,longitude:float,timestamp:timestamp,meter_reading:float,meter_increment:float,ride_status:string,passenger_count:integer \
  -t "${DATASET_NAME}.${TABLE_NAME}"

echo ">>> Creating Cloud Storage bucket..."
gcloud storage buckets create "gs://${BUCKET_NAME}/" --location="${LOCATION}"

# ---------- Task 4: Run the Dataflow pipeline ----------
echo ">>> Task 4: Deploying the Pub/Sub to BigQuery Dataflow template..."
gcloud dataflow jobs run "${JOB_NAME}" \
  --gcs-location "gs://dataflow-templates-${REGION}/latest/PubSub_to_BigQuery" \
  --region "${REGION}" \
  --worker-machine-type e2-medium \
  --staging-location "gs://${BUCKET_NAME}/temp" \
  --parameters "inputTopic=${INPUT_TOPIC},outputTableSpec=${PROJECT_ID}:${DATASET_NAME}.${TABLE_NAME}"

# ---------- Wait for the pipeline to start and data to arrive ----------
echo ">>> Waiting 3 minutes for the pipeline to start and data to populate..."
sleep 180

# ---------- Task 5: Query the data ----------
echo ">>> Task 5: Querying the BigQuery table..."
bq query --use_legacy_sql=false \
  "SELECT * FROM \`${PROJECT_ID}.${DATASET_NAME}.${TABLE_NAME}\` LIMIT 1000"

echo ">>> Done! Check the Dataflow job status with:"
echo "    gcloud dataflow jobs list --region=${REGION}"

-----------------------------------------------------------------------------------------------------------

#!/bin/bash
# Exit immediately if a command exits with a non-zero status
set -e
# ==========================================
# CONFIGURATION VARIABLES
# ==========================================
gcloud auth login --no-launch-browser
export PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)
export ZONE=$(gcloud compute project-info describe \
   --format="value(commonInstanceMetadata.items[google-compute-default-zone])")
export REGION=${ZONE%-*}
export LOCATION="US"

gcloud config set project $PROJECT_ID
gcloud config set compute/region $REGION
gcloud config set compute/zone $ZONE


BUCKET_NAME="${PROJECT_ID}"        # Uses Project ID as the globally unique bucket name
DATASET_NAME="taxirides"
TABLE_NAME="realtime"
JOB_NAME="iotflow"

echo "Using Project ID: $PROJECT_ID"
echo "Using Region: $REGION"
echo "Using Bucket Name: $BUCKET_NAME"

# ==========================================
# TASK 1: Reset / Enable Dataflow API
# ==========================================
echo "Task 1: Resetting and enabling Dataflow API..."
gcloud services disable dataflow.googleapis.com --project "$PROJECT_ID" --force
gcloud services enable dataflow.googleapis.com --project "$PROJECT_ID"

# ==========================================
# TASK 2: Create BigQuery Dataset and Table
# ==========================================
echo "Task 2: Creating BigQuery dataset ($DATASET_NAME)..."
bq mk --project_id="$PROJECT_ID" "$DATASET_NAME" || echo "Dataset might already exist."

echo "Creating BigQuery table ($DATASET_NAME.$TABLE_NAME)..."
bq mk \
  --project_id="$PROJECT_ID" \
  --time_partitioning_field timestamp \
  --schema ride_id:string,point_idx:integer,latitude:float,longitude:float,\
timestamp:timestamp,meter_reading:float,meter_increment:float,ride_status:string,\
passenger_count:integer \
  -t "$DATASET_NAME.$TABLE_NAME" || echo "Table might already exist."

# ==========================================
# TASK 2 (Cont.): Create Cloud Storage Bucket
# ==========================================
echo "Creating Cloud Storage bucket (gs://$BUCKET_NAME)..."
export BUCKET_NAME="$BUCKET_NAME"
gcloud storage buckets create "gs://$BUCKET_NAME/" --project="$PROJECT_ID" || echo "Bucket might already exist."

# ==========================================
# TASK 4: Run the Dataflow Pipeline Template
# ==========================================
echo "Task 4: Deploying Dataflow Template (Pub/Sub to BigQuery)..."
gcloud dataflow jobs run "$JOB_NAME" \
    --gcs-location "gs://dataflow-templates-${REGION}/latest/PubSub_to_BigQuery" \
    --region "$REGION" \
    --worker-machine-type "e2-medium" \
    --staging-location "gs://$BUCKET_NAME/temp" \
    --parameters inputTopic="projects/pubsub-public-data/topics/taxirides-realtime",outputTableSpec="${PROJECT_ID}:${DATASET_NAME}.${TABLE_NAME}"

echo "Script executed successfully! Your streaming pipeline is now running."

# ==========================================
# Task 5: Submit Verification Query
# ==========================================
echo "[5/5] Waiting for pipeline initialization and running test query..."
echo "Sleeping for 30 seconds to allow the pipeline to start..."
sleep 30 

bq query --use_legacy_sql=false \
"SELECT * FROM \`${PROJECT_ID}.${DATASET_NAME}.${TABLE_NAME}\` LIMIT 1000"

echo "=========================================="
echo "Lab script completed successfully!"
echo "=========================================="

echo
echo "Check All the Task, if the task 5 is not successful, press the "task" button for 30 second once, if doesn't try again until it shows completed"
echo
echo "Check All the Task, if the task 4 is not successful, kindly wait for 15 second, it run automatically"
echo
sleep 15

#!/bin/bash
# Re-run ONLY Task 4 (Run the Pipeline) - the remaining 20 points

#PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
BUCKET_NAME="$PROJECT_ID"
DATASET_NAME="taxirides"
TABLE_NAME="realtime"
JOB_NAME="iotflow"

echo "Project: $PROJECT_ID | Region: $REGION"

# Make sure the Dataflow API is enabled (do NOT disable it again)
gcloud services enable dataflow.googleapis.com --project "$PROJECT_ID"

# Cancel any old active 'iotflow' job in us-west1 so the name isn't blocked
OLD_JOBS=$(gcloud dataflow jobs list --region "$REGION" --status=active \
  --filter="name=$JOB_NAME" --format="value(JOB_ID)" 2>/dev/null)
if [ -n "$OLD_JOBS" ]; then
  echo "Cancelling existing active job(s): $OLD_JOBS"
  gcloud dataflow jobs cancel $OLD_JOBS --region "$REGION"
  sleep 20
fi

# Launch the pipeline (retry up to 3 times in case the API is still warming up)
for i in 1 2 3; do
  echo "Launching Dataflow job (attempt $i)..."
  if gcloud dataflow jobs run "$JOB_NAME" \
      --gcs-location "gs://dataflow-templates-${REGION}/latest/PubSub_to_BigQuery" \
      --region "$REGION" \
      --worker-machine-type "e2-medium" \
      --staging-location "gs://${BUCKET_NAME}/temp" \
      --parameters inputTopic="projects/pubsub-public-data/topics/taxirides-realtime",outputTableSpec="${PROJECT_ID}:${DATASET_NAME}.${TABLE_NAME}"; then
    break
  fi
  echo "Launch failed, retrying in 20s..."
  sleep 20
done

# Show job status
echo "Waiting 30s, then checking job status..."
sleep 30
gcloud dataflow jobs list --region "$REGION" --filter="name=$JOB_NAME"

echo "Done. Now click 'Check my progress' for 'Run the Pipeline'."


==========================================================================================

gcloud auth login --no-launch-browser
export PROJECT_ID=$(gcloud config get-value project 2>/dev/null)

export ZONE=$(gcloud compute project-info describe \
  --format="value(commonInstanceMetadata.items[google-compute-default-zone])" 2>/dev/null)
[ -z "$ZONE" ] && ZONE=$(gcloud config get-value compute/zone 2>/dev/null)

export REGION=$(gcloud compute project-info describe \
  --format="value(commonInstanceMetadata.items[google-compute-default-region])" 2>/dev/null)
[ -z "$REGION" ] && [ -n "$ZONE" ] && REGION=${ZONE%-*}
[ -z "$REGION" ] && REGION=$(gcloud config get-value compute/region 2>/dev/null)
[ -z "$REGION" ] && REGION=us-central1      # last-resort fallback (the lab's region)

export BUCKET_NAME=$PROJECT_ID

gcloud config set project $PROJECT_ID
gcloud config set compute/region $REGION
[ -n "$ZONE" ] && gcloud config set compute/zone $ZONE

#echo "PROJECT_ID=$PROJECT_ID  ZONE=$ZONE  REGION=$REGION  BUCKET=$BUCKET_NAME"

gcloud services disable dataflow.googleapis.com --project $PROJECT_ID --force
gcloud services enable dataflow.googleapis.com --project $PROJECT_ID
sleep 30

bq mk taxirides || true

bq mk --time_partitioning_field timestamp \
  --schema ride_id:string,point_idx:integer,latitude:float,longitude:float,timestamp:timestamp,meter_reading:float,meter_increment:float,ride_status:string,passenger_count:integer \
  -t taxirides.realtime || true

gcloud storage buckets create gs://$BUCKET_NAME/ || true

# free the job name if an old iotflow is still active in this region
for id in $(gcloud dataflow jobs list --region $REGION --status=active \
  --filter="name=iotflow" --format="value(id)"); do
  gcloud dataflow jobs cancel $id --region $REGION
done
sleep 20

for i in 1 2 3; do
  gcloud dataflow jobs run iotflow \
    --gcs-location gs://dataflow-templates-$REGION/latest/PubSub_to_BigQuery \
    --region $REGION \
    --worker-machine-type e2-medium \
    --staging-location gs://$BUCKET_NAME/temp \
    --parameters inputTopic=projects/pubsub-public-data/topics/taxirides-realtime,outputTableSpec=$PROJECT_ID:taxirides.realtime \
    && break
  echo "retrying in 20s..."; sleep 20
done

gcloud dataflow jobs list --region $REGION --status=active

sleep 60
bq query --use_legacy_sql=false "SELECT * FROM \`$PROJECT_ID.taxirides.realtime\` LIMIT 1000"