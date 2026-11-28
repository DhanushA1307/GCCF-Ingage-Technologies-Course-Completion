GCCF – Ingage Technologies Course Completion
📌 Project Overview

This repository contains hands-on lab exercises completed as part of the Google Cloud Computing Foundation (GCCF) – Ingage Technologies program.

The project is organized into four course folders. Each folder contains multiple hands-on lab exercises implemented using shell scripts.

A menu-driven Bash script (choose_course.sh) is provided to make it easy to select a course and execute the corresponding lab exercise.

📂 Project Structure
text
GCCF-Ingage-Technologies-Course-Completion/
│
├── Course_1/
│   ├── A Tour of Google Cloud Hands-on Labs.sh
│   ├── Create VM.sh
│   ├── APP ENGINE.sh
│   └── ...
│
├── Course_2/
│   ├── Manage Cloud Storage with the Google Cloud CLI.sh
│   ├── Pub_and_Sub Python.sh
│   └── ...
│
├── Course_3/
│   ├── Multiple VPC.sh
│   ├── Control Access to VPC Networks Using Firewall Rules and IAM.sh
│   └── ...
│
├── Course_4/
│   ├── Manage Apache Spark Clusters Using the gcloud CLI.sh
│   ├── Build a Streaming Pipeline Using Dataflow Templates.sh
│   └── ...
│
└── choose_course.sh

🛠️ Prerequisites

Make sure you have the following installed:

Linux / Ubuntu or Windows Subsystem for Linux (WSL).
Bash Shell to execute shell scripts.
Git to clone the repository.
Google Cloud CLI (gcloud) for Google Cloud lab exercises.
An active Google Cloud account with the required permissions.
🚀 Installation and Setup
Step 1: Clone the Repository
bash
git clone https://github.com/DhanushA1307/GCCF-Ingage-Technologies-Course-Completion.git

Step 2: Navigate to the Project Directory
bash
cd GCCF-Ingage-Technologies-Course-Completion

Step 3: Give Execution Permission
bash
chmod +x choose_course.sh

▶️ How to Execute choose_course.sh

Run the following command from the repository directory:

bash
./choose_course.sh


Alternatively, you can execute it using:

bash
bash choose_course.sh

Step 4: Select a Course

After execution, the script displays four available courses:

text
1. Course_1
2. Course_2
3. Course_3
4. Course_4

Enter the Course Number:


Enter your preferred course number (1–4).

Step 5: Select a Lab Exercise

After selecting a course, the script displays the available lab exercises with their corresponding numbers.

Example:

text
1: A Tour of Google Cloud Hands-on Labs
2: Create VM
3: APP ENGINE
4: Deploy an Application to Google Kubernetes Engine
5: Getting Started with Cloud Shell and gcloud
6: Deploy a Cloud Run Function via the Command Line

Enter the Input number for Choose the file name:


Enter the corresponding number to select the lab exercise.

Step 6: Execute the Selected Lab

Once you select a lab, the script automatically executes the corresponding .sh file using Bash.

You do not need to manually navigate into the course folders or execute individual scripts.

📚 Available Courses
Course	Description
Course_1	Introduction to Google Cloud and Compute Services
Course_2	Cloud Storage, Pub/Sub, APIs and IAM
Course_3	VPC Networking, Firewall Rules and Cloud Monitoring
Course_4	Apache
