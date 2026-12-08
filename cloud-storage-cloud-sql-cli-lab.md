# Google Cloud Fundamentals: Cloud Storage & Cloud SQL — End-to-End CLI Guide

This document provides the complete `gcloud` CLI walkthrough for deploying an Apache/PHP web server on Compute Engine, storing a public image in Cloud Storage, provisioning a Cloud SQL MySQL database, and connecting the application end to end.

---

## Prerequisites & Environment Setup

Set your lab project, region, zone, and Cloud Storage multi-region location (`US`, `EU`, or `ASIA`—pick the multi-region closest to your assigned lab region):

```bash
export PROJECT_ID="qwiklabs-gcp-04-28983941dabd"
export REGION="us-west1"
export ZONE="us-west1-b"
export LOCATION="US"

gcloud config set project "$PROJECT_ID"
```

*(If running in Cloud Shell, `$DEVSHELL_PROJECT_ID` is already set, so you can use `export PROJECT_ID="$DEVSHELL_PROJECT_ID"`.)*

---

## Task 1: Verify Account & Project Context

Confirm you are signed in with your lab credentials and targeting the lab project:

```bash
gcloud auth list
gcloud config list project
```

---

## Task 2: Deploy a Web Server VM Instance (`bloghost`)

### 2.1 Create the startup script file

Create a local `startup.sh` file to install Apache, PHP, and the PHP MySQL driver when the VM boots:

```bash
cat << 'EOF' > startup.sh
#!/bin/bash
export DEBIAN_FRONTEND=noninteractive
# 1. Refresh the local package index
apt-get update -y
# 2. Install packages silently without interactive prompts
apt-get install -y apache2 php libapache2-mod-php php-mysql
# 3. Enable and restart Apache via systemd
systemctl enable apache2
systemctl restart apache2
EOF
```

### 2.2 Create the `bloghost` VM instance

In the Cloud Console, checking **Allow HTTP traffic** adds the `http-server` network tag to the VM and ensures the `default-allow-http` firewall rule exists. In the CLI, pass `--tags=http-server` and `--metadata-from-file=startup-script=startup.sh`:

```bash
gcloud compute instances create bloghost \
  --zone="$ZONE" \
  --machine-type=e2-standard-2 \
  --image-family=debian-12 \
  --image-project=debian-cloud \
  --tags=http-server \
  --metadata-from-file=startup-script=startup.sh
```

### 2.3 Ensure HTTP traffic (`tcp:80`) is allowed

Check if `default-allow-http` already exists; if not, create it for instances tagged `http-server`:

```bash
gcloud compute firewall-rules describe default-allow-http 2>/dev/null || \
gcloud compute firewall-rules create default-allow-http \
  --network=default \
  --direction=INGRESS \
  --action=ALLOW \
  --rules=tcp:80 \
  --source-ranges=0.0.0.0/0 \
  --target-tags=http-server
```

### 2.4 Record `bloghost`'s internal and external IP addresses

Wait ~1–2 minutes for the startup script to finish installing Apache and PHP, then save the VM's IP addresses:

```bash
gcloud compute instances list

export VM_INTERNAL_IP=$(gcloud compute instances describe bloghost \
  --zone="$ZONE" \
  --format="value(networkInterfaces[0].networkIP)")

export VM_EXTERNAL_IP=$(gcloud compute instances describe bloghost \
  --zone="$ZONE" \
  --format="value(networkInterfaces[0].accessConfigs[0].natIP)")

echo "bloghost Internal IP: $VM_INTERNAL_IP"
echo "bloghost External IP: $VM_EXTERNAL_IP"
```

---

## Task 3: Create a Cloud Storage Bucket & Public Image

Cloud Storage bucket names must be globally unique, so this lab uses your project ID (`$DEVSHELL_PROJECT_ID` in Cloud Shell) as the bucket name.

### 3.1 Activate Cloud Shell & set `LOCATION`

Open **Cloud Shell** in the Google Cloud console toolbar (click **Continue** if prompted).

Set the multi-region location closest to your assigned region (`us-west1` → `US`):

```bash
export LOCATION=US
# Or:
# export LOCATION=EU
# export LOCATION=ASIA
```

*(Note: In Cloud Shell, `$DEVSHELL_PROJECT_ID` is pre-populated with your project ID. If running from a local terminal instead of Cloud Shell, set `export DEVSHELL_PROJECT_ID="$PROJECT_ID"` first.)*

### 3.2 Create the bucket

Fine-grained ACLs are enabled by default (`--no-uniform-bucket-level-access`), which allows object-level ACL grants in step 3.5:

```bash
gcloud storage buckets create -l $LOCATION gs://$DEVSHELL_PROJECT_ID
```

*(Click **Authorize** if prompted in Cloud Shell.)*

### 3.3 Retrieve the sample banner image

```bash
gcloud storage cp gs://cloud-training/gcpfci/my-excellent-blog.png my-excellent-blog.png
```

### 3.4 Upload the image to your bucket

```bash
gcloud storage cp my-excellent-blog.png gs://$DEVSHELL_PROJECT_ID/my-excellent-blog.png
```

### 3.5 Make the object publicly readable

```bash
gcloud storage objects update gs://$DEVSHELL_PROJECT_ID/my-excellent-blog.png \
  --add-acl-grant=entity=allUsers,role=READER
```

### 3.6 Verify object metadata & public URL

```bash
gcloud storage objects describe gs://$DEVSHELL_PROJECT_ID/my-excellent-blog.png \
  --format="yaml(name,bucket,acl)"

export IMAGE_URL="https://storage.googleapis.com/$DEVSHELL_PROJECT_ID/my-excellent-blog.png"
echo "Public Image URL: $IMAGE_URL"
```

---

## Task 4: Create & Configure the Cloud SQL Instance (`blog-db`)

### 4.1 Create the MySQL instance in the same zone as `bloghost`

This creates an Enterprise-edition MySQL 8.0 instance with single-zone (`zonal`) availability in `$ZONE` and permits unencrypted connections (`--ssl-mode=ALLOW_UNENCRYPTED_AND_ENCRYPTED`) for this lab:

```bash
gcloud sql instances create blog-db \
  --database-version=MYSQL_8_0 \
  --edition=enterprise \
  --cpu=2 \
  --memory=8GiB \
  --availability-type=zonal \
  --zone="$ZONE" \
  --ssl-mode=ALLOW_UNENCRYPTED_AND_ENCRYPTED \
  --root-password='Passw0rd1!'
```

*(Note: Instance creation takes several minutes. If your project has tighter CPU quota, you can substitute `--tier=db-f1-micro` or `--tier=db-g1-small` instead of `--cpu=2 --memory=8GiB`.)*

### 4.2 Record `blog-db`'s Public IP address

```bash
export CLOUDSQL_IP=$(gcloud sql instances list \
  --flatten="ipAddresses[]" \
  --filter="name=blog-db AND ipAddresses.type=PRIMARY" \
  --format="value(ipAddresses.ipAddress)")

echo "Cloud SQL Public IP: $CLOUDSQL_IP"
```

### 4.3 Create the database user (`blogdbuser`)

```bash
gcloud sql users create blogdbuser \
  --instance=blog-db \
  --host=% \
  --password='Passw0rd1!'
```

### 4.4 Authorize `bloghost`'s external IP address

Add `bloghost`'s **external** IP with `/32` so the VM can reach `blog-db`'s Public IP:

```bash
gcloud sql instances patch blog-db \
  --authorized-networks="${VM_EXTERNAL_IP}/32" \
  --quiet
```

> **Note:** `--authorized-networks` replaces any existing authorized networks list on the instance. Always use the VM's **external** IP (`${VM_EXTERNAL_IP}/32`), not its internal IP, when connecting over Cloud SQL Public IP.

---

## Task 5: Configure the PHP App on `bloghost` to Use Cloud SQL

### 5.1 Connect to `bloghost` via SSH (or run commands remotely)

To open an interactive SSH session on `bloghost`:

```bash
gcloud compute ssh bloghost --zone="$ZONE"
```

### 5.2 Create the initial `index.php` (before plugging in Cloud SQL details)

On `bloghost`, write `/var/www/html/index.php` with placeholder values `CLOUDSQLIP` and `DBPASSWORD` first to verify Apache + PHP work and observe the expected connection error:

```bash
sudo tee /var/www/html/index.php > /dev/null << 'EOF'
<html>
<head><title>Welcome to my excellent blog</title></head>
<body>
<h1>Welcome to my excellent blog</h1>
<?php
$dbserver = "CLOUDSQLIP";
$dbuser = "blogdbuser";
$dbpassword = "DBPASSWORD";
// In a production blog, we would not store the MySQL
// password in the document root. Instead, we would store
// it in Secret Manager. For more information see
// https://cloud.google.com/sql/docs/mysql/use-secret-manager

try {
    $conn = new PDO("mysql:host=$dbserver;dbname=mysql", $dbuser, $dbpassword);
    // set the PDO error mode to exception
    $conn->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    echo "Connected successfully";
} catch(PDOException $e) {
    echo "Database connection failed:: " . $e->getMessage();
}
?>
</body>
</html>
EOF

sudo systemctl restart apache2
```

Test from your local shell/Cloud Shell (or open `http://<VM_EXTERNAL_IP>/index.php` in your browser):

```bash
curl -s "http://$VM_EXTERNAL_IP/index.php"
```

**Expected output:** Contains `Database connection failed:: ...` because `CLOUDSQLIP` and `DBPASSWORD` are still placeholders.

### 5.3 Update `index.php` with the Cloud SQL Public IP and password

From your local shell/Cloud Shell (or replace the values directly in `/var/www/html/index.php` over SSH), update `CLOUDSQLIP` and `DBPASSWORD` and restart Apache:

```bash
gcloud compute ssh bloghost --zone="$ZONE" --command="sudo sed -i 's/CLOUDSQLIP/$CLOUDSQL_IP/' /var/www/html/index.php"
gcloud compute ssh bloghost --zone="$ZONE" --command='sudo sed -i "s/DBPASSWORD/Passw0rd1!/" /var/www/html/index.php && sudo systemctl restart apache2'
```

Verify the connection:

```bash
curl -s "http://$VM_EXTERNAL_IP/index.php"
```

**Expected output:** Contains `Connected successfully`.

---

## Task 6: Embed the Cloud Storage Banner Image in `index.php`

### 6.1 Insert the `<img src='...'>` tag before `<h1>`

Update `/var/www/html/index.php` so the public Cloud Storage image appears directly above the `<h1>` heading, then restart Apache:

```bash
gcloud compute ssh bloghost --zone="$ZONE" --command="
sudo sed -i \"s|<h1>Welcome to my excellent blog</h1>|<img src='$IMAGE_URL'>\n<h1>Welcome to my excellent blog</h1>|\" /var/www/html/index.php
sudo systemctl restart apache2
"
```

*(If editing manually on `bloghost` with `sudo nano /var/www/html/index.php`, place `<img src='https://storage.googleapis.com/<YOUR_PROJECT_ID>/my-excellent-blog.png'>` on the line immediately before `<h1>Welcome to my excellent blog</h1>`.)*

### 6.2 Verify the rendered page

```bash
curl -s "http://$VM_EXTERNAL_IP/index.php"
```

Open `http://<VM_EXTERNAL_IP>/index.php` in a browser—you should see the banner image from Cloud Storage, the heading **Welcome to my excellent blog**, and **Connected successfully**.

---

## Summary Architecture

| Component | Name | Key Configuration |
| :--- | :--- | :--- |
| **Compute Engine VM** | `bloghost` | `e2-standard-2`, Debian 12, Apache + PHP + `php-mysql`, `http-server` tag (`tcp:80`) |
| **Cloud Storage Bucket** | `gs://$PROJECT_ID` | Multi-region (`US` / `EU` / `ASIA`), `my-excellent-blog.png` with `allUsers:READER` ACL |
| **Cloud SQL Instance** | `blog-db` | MySQL 8.0, Enterprise (`zonal`), unencrypted traffic allowed, authorized network `${VM_EXTERNAL_IP}/32` |
| **Cloud SQL User** | `blogdbuser` | Host `%`, password `Passw0rd1!` |

---

## Optional Cleanup

If you are running this outside a temporary lab and want to remove the created resources:

```bash
# Delete the Compute Engine VM and local helper files
gcloud compute instances delete bloghost --zone="$ZONE" --quiet
rm -f startup.sh my-excellent-blog.png

# Delete the Cloud SQL instance
gcloud sql instances delete blog-db --quiet

# Delete the Cloud Storage object and bucket
gcloud storage rm -r "gs://$PROJECT_ID"
```
