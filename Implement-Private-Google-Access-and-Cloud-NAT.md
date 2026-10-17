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
gcloud compute networks create privatenet --subnet-mode=custom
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
gcloud storage buckets create gs://my-bucket-sns \
    --location=EU \
    --default-storage-class=standard

gcloud storage buckets create gs://my-bucket-sns --location=EU --default-storage-class=standard
```
Replicates data across multiple regions in the United States

**Store the Bucket Name in an Environment Variable:**

To connect to vm-internal, run the following command
```bash
gcloud compute ssh vm-internal --zone eu-west4 --tunnel-through-iap
```
   Run the following command in your Cloud Shell (replace `[enter your bucket name here]` with your actual unique bucket name):
   ```bash
   export MY_BUCKET=[enter your bucket name here]
   export MY_BUCKET=my-bucket-sns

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
```bash
gcloud storage ls gs://$MY_BUCKET
gcloud storage ls --recursive gs://$MY_BUCKET
gcloud storage ls --long gs://$MY_BUCKET
```

Tip: You can click on the image name in the console to view an example of how Private Google Access is implemented.

### Summary Table
|EnvironmentCan |it access the Google Bucket? |ReasonCloud 
| :--- | :--- | :---
|Shell | ✅ Yes (Success) | Runs on external Google infrastructure, unaffected by your VPC settings.
|Internal VM| ❌ No (Timeout/Fail) | Lacks an external IP and lacks Private Google Access to route to Google APIs.


### Enable Private Google Access
```bash
gcloud compute networks subnets update privatenet-subnet \
    --region=us-west1 \
    --enable-private-ip-google-access
```
|EnvironmentCan |it access the Google Bucket? |ReasonCloud 
| :--- | :--- | :---
|Shell | ✅ Yes (Success) | Runs on external Google infrastructure, unaffected by your VPC settings.
|Internal VM|✅ Yes (Success) | Lacks an external IP however Private Google Access to route to Google APIs.

* Run the following command, in Cloud Shell for vm-internal, to try to copy the image to vm-internal.
```bash
gcloud storage cp gs://$MY_BUCKET/*.svg .


# Task 3. Configure a Cloud NAT gateway

Although vm-internal can now access certain Google APIs and services without an external IP address, the instance cannot access the internet for updates and patches. Configure a Cloud NAT gateway, which allows vm-internal to reach the internet.

Try to update the VM instances
In Cloud Shell, to try to re-synchronize the package index, run the following:
```bash
sudo apt-get update
ping google.com

|Property	|Value (type value or select option as specified)
|:--- | :---
|Gateway name	|nat-config
|Network	|privatenet
|Region	|REGION

```bash
gcloud compute routers create nat-router-us-west1 \
    --network=privatenet \
    --region=us-west1

### Verify the Cloud NAT gateway

It may take up to 3 minutes for the NAT configuration to propagate to the VM, so wait at least a minute before trying to access the internet again.

In Cloud Shell for vm-internal, to try to re-synchronize the package index of vm-internal, run the following command:

```bash
sudo apt-get update
```

# Task 4. Configure and view logs with Cloud NAT Logging

Cloud NAT logging allows you to log NAT connections and errors. When Cloud NAT logging is enabled, one log entry can be generated for each of the following scenarios:

* When a network connection using NAT is created.
* When a packet is dropped because no port was available for NAT.
You can opt to log both kinds of events, or just one or the other. Created logs are sent to Cloud Logging.


# Enabling and Viewing Cloud NAT Logging

## 1. Enabling Logging
If logging is enabled, all collected logs are sent to **Cloud Logging** by default. You can filter these so that only certain logs are sent. 

You can specify these values when you create a NAT gateway or by editing one after creation. The following directions show how to enable logging for an existing NAT gateway:

1. In the Google Cloud console, in the **Navigation menu**, click **Network services** > **Cloud NAT**.
2. Click on the `nat-config` gateway and then click **Edit**.
3. Click the **Advanced configurations** dropdown to open that section.
4. For **Logging**, select **Translation and errors** and then click **Save**.

---

## 2. NAT Logging in Cloud Logging
Now that you have set up Cloud NAT logging for the `nat-config` gateway, let's find out where we can view our logs:

1. Click on `nat-config` to expose its details. 
2. Click on **View in Logs Explorer**. This will open a new tab with the Logs Explorer.

*Note: You may notice that there aren't any logs yet—that's because we just enabled this feature for the gateway.*

---

## 3. Generating Logs
Cloud NAT logs are generated for the following sequences:
* When a network connection using NAT is created.
* When a packet is dropped because no port was available for NAT.

Let's connect the host to the internal VM again to see if any logs are generated:

1. In Cloud Shell for `vm-internal`, to try to re-synchronize the package index, run:
   ```bash
   gcloud compute ssh vm-internal --zone ZONE --tunnel-through-iap
   ```

## 4.  Viewing Logs
* Return to your Logs Explorer tab, and in the navigation menu, click Logs Explorer.

* You should see two new logs generated after connecting to the internal VM.

Note: You may need to wait for a few minutes. If you are still unable to see the logs, repeat the steps from the Generating logs section and refresh the logging page.

As we see, the logs give us details on the VPC network we connected to and the connection method we used. Feel free to expand different labels and details.

## 5. Summary & Review
You created vm-internal, an instance with no external IP address, and connected to it securely using an IAP tunnel. Then you enabled Private Google Access, configured a Cloud NAT gateway, and verified that vm-internal can access Google APIs, services, and other public IP addresses.

* Security & Isolation: VM instances without external IP addresses are isolated from external networks. Using Cloud NAT, these instances can safely access the internet for updates, patches, and bootstrapping.

* High Availability: As a managed service, Cloud NAT provides high availability without manual user intervention.

* Identity-Aware Proxy (IAP): IAP uses your existing project roles and permissions when connecting to VM instances. By default, instance owners are the only users that have the IAP Secured Tunnel User role. (For more details, see the Grant access to additional users Guide in the Cloud Architecture Center).


















