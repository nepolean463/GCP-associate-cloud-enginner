# Implement Private Google Access and Cloud NAT

## Objectives
In this lab, you learn how to perform the following tasks:

* Configure a VM instance that doesn't have an external IP address
* Connect to a VM instance using an Identity-Aware Proxy (IAP) tunnel
* Enable Private Google Access on a subnet
* Configure a Cloud NAT gateway
* Verify access to public IP addresses of Google APIs and services and other connections to the internet


## **Task 1. Create the VM instance**

## **Create a VPC network and firewall rules**

| Property | Value
| :--- | :--
| Network Name | privatenet
| subnet Name | privatenet-us
| Region | us-west1
| IPv4 Range | 10.130.0.0/20




```bash
gcloud compute networks create preivatenet --subnet-mode=custom
gcloud compute networks create subnets privatenet-us --range=10.130.0.0/20 --network=privatenet --region=us-west1
```

|Property	| Value (type or select)
| :--- | :---
|Name	| privatenet-allow-ssh
|Network	|privatenet
Targets	|All instances in the network
|Source filter	|IPv4 ranges
|Source IPv4 ranges	| 35.235.240.0/20
|Protocols and ports	|Specified protocols and ports

```bash

gcloud compute firewall-rules create privatenet-allow-ssh --network=privatenet --direction=INGRESS --action=ALLOW --rules=tcp:22 --source-ranges=35.235.240.0/20

gcloud compute firewall-rules create privatenet-allow-ssh --direction=INGRESS --priority=1000 --network=privatenet --action=ALLOW --rules=tcp:22 --source-ranges=35.235.240.0/20
```

***Machine configuration***

|Property	|Value (type or select)
|:--- |:---
|Name	|vm-internal
|Region	|REGION
|Zone	|ZONE
|Series	|E2
|Machine type	|e2-standard-2 (2vCPU, 1 core, 8 GB memory)


***Networking***

|Property	|Value (type value or select option as specified)
|:--- |:---
|Network	|privatenet
|Subnetwork	|privatenet-us
|External IPv4 address	|None

```bash
gcloud compute instances create vm-internal \
    --zone=us-west1-a \
    --machine-type=e2-standard-2 \
    --subnet=privatenet-us \
    --no-address
```

# SSH to vm-internal to test the IAP tunnel
```bash
gcloud compute ssh vm-internal --zone us-west1-a --tunnel-through-iap
```

* To test the external connectivity of vm-internal, run the following command:
``` bash
ping -c 2 www.google.com
```
This should not work because vm-internal has no external IP address!

## ***Task 2. Enable Private Google Access***
VM instances that have no external IP addresses can use Private Google Access to reach external IP addresses of Google APIs and services. By default, Private Google Access is disabled on a VPC network.

### ***Create a Cloud Storage bucket***

Create a Cloud Storage bucket to test access to Google APIs and services.

|Property	|Value (type value or select option as specified)
| :--- |:---
|Name	|Enter a globally unique name
|Location type	|Multi-region

### Step: Create a Multi-Region Cloud Storage Bucket

To ensure high availability and geo-redundancy, deploy your bucket across a multi-region scope (e.g., `US`):

```bash
gcloud storage buckets create gs://my-multiregion-bucket-unique \
    --location=US \
    --default-storage-class=standard
```
Replicates data across multiple regions in the United States

**Store the Bucket Name in an Environment Variable:**
   Run the following command in your Cloud Shell (replace `[enter your bucket name here]` with your actual unique bucket name):
   ```bash
   export MY_BUCKET=[enter your bucket name here]

echo $MY_BUCKET
```
Step: Copy an Image File into Your Bucket
To test your private network or storage configurations, copy a sample image from a public Cloud Storage bucket into your own bucket:

Run the Copy Command in Cloud Shell:

```bash
gcloud storage cp gs://cloud-training/gcpnet/private/access.svg gs://$MY_BUCKET
```
***Verify via the Cloud Console:***

Go to the Cloud Storage browser in the console and click your bucket name.
Confirm that the file access.svg is present.

Tip: You can click on the image name in the console to view an example of how Private Google Access is implemented.

### Summary Table
|EnvironmentCan |it access the Google Bucket? |ReasonCloud 
| :--- | :--- | :---
|Shell | ✅ Yes (Success) | Runs on external Google infrastructure, unaffected by your VPC settings.
|Internal VM| ❌ No (Timeout/Fail) | Lacks an external IP and lacks Private Google Access to route to Google APIs.


### Enable Private Google Access

|EnvironmentCan |it access the Google Bucket? |ReasonCloud 
| :--- | :--- | :---
|Shell | ✅ Yes (Success) | Runs on external Google infrastructure, unaffected by your VPC settings.
|Internal VM|✅ Yes (Success) | Lacks an external IP however Private Google Access to route to Google APIs.

* Run the following command, in Cloud Shell for vm-internal, to try to copy the image to vm-internal.
```bash
gcloud storage cp gs://$MY_BUCKET/*.svg .


# Task 3. Configure a Cloud NAT gateway

Although vm-internal can now access certain Google APIs and services without an external IP address, the instance cannot access the internet for updates and patches. Configure a Cloud NAT gateway, which allows vm-internal to reach the internet.



















