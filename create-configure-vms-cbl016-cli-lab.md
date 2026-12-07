# Create and Configure Virtual Machines (CBL016) — End-to-End CLI Guide (MOP)

This document provides the complete end-to-end `gcloud` CLI Method of Procedure (MOP) for **CBL016: Create and Configure Virtual Machines**—provisioning a Debian 12 Compute Engine VM (`mc-server`) with a static external IP, a 50 GB SSD data disk (`minecraft-disk`), Storage Read/Write API scopes, firewall rules (`tcp:25565`), a Minecraft server running inside `screen`, automated Cloud Storage backups via `cron`, and startup/shutdown maintenance metadata scripts.

---

## Prerequisites & Environment Setup

Set your lab project ID, region, and zone before running the commands below (replace `YOUR_PROJECT_ID` with your assigned Qwiklabs project ID):

```bash
export PROJECT_ID="qwiklabs-gcp-01-52eb8c72c8e5"
export REGION="us-east1"
export ZONE="us-east1-c"

gcloud config set project "$PROJECT_ID"
```

*(If running in Cloud Shell, `$DEVSHELL_PROJECT_ID` is already set, so you can run `export PROJECT_ID="$DEVSHELL_PROJECT_ID"`.)*

---

## Task 1: Create the VM (`mc-server`)

### 1.1 Reserve the static external IP address (`mc-server-ip`)

```bash
gcloud compute addresses create mc-server-ip --region="$REGION"

export STATIC_IP=$(gcloud compute addresses describe mc-server-ip \
  --region="$REGION" \
  --format="value(address)")

echo "Reserved Static External IP: $STATIC_IP"
```

### 1.2 Create the VM with 50 GB SSD disk, network tag, static IP, and Storage Read/Write scope

> **Important:** Setting `device-name=minecraft-disk` inside `--create-disk` ensures Linux creates `/dev/disk/by-id/google-minecraft-disk` (otherwise Compute Engine defaults to `persistent-disk-1`). Including `default,storage-rw` (or `cloud-platform`) grants Read/Write access to Cloud Storage while keeping default logging/monitoring scopes.

```bash
gcloud compute instances create mc-server \
  --zone="$ZONE" \
  --machine-type=e2-medium \
  --image-family=debian-12 \
  --image-project=debian-cloud \
  --create-disk=name=minecraft-disk,size=50GB,type=pd-ssd,mode=rw,device-name=minecraft-disk,auto-delete=no \
  --tags=minecraft-server \
  --address=mc-server-ip \
  --scopes=default,storage-rw
```

Verify the VM, attached disk, static IP, and tags:

```bash
gcloud compute instances describe mc-server --zone="$ZONE" \
  --format="yaml(name,zone,machineType,tags.items,networkInterfaces[0].accessConfigs[0].natIP,disks[].deviceName)"
```

---

## Task 2: Prepare the Data Disk

Connect to `mc-server` via SSH:

```bash
gcloud compute ssh mc-server --zone="$ZONE"
```

Inside the `mc-server` SSH session, create the `/home/minecraft` mount point, format `google-minecraft-disk` as `ext4`, and mount it:

```bash
sudo mkdir -p /home/minecraft

sudo mkfs.ext4 -F -E lazy_itable_init=0,lazy_journal_init=0,discard \
  /dev/disk/by-id/google-minecraft-disk

sudo mount -o discard,defaults /dev/disk/by-id/google-minecraft-disk /home/minecraft
```

Verify the 50 GB disk is mounted at `/home/minecraft`:

```bash
df -h /home/minecraft
```

---

## Task 3: Install and Run the Minecraft Application

Run all steps below inside the `mc-server` SSH session.

### 3.1 Install headless JRE and `wget`

```bash
sudo apt-get update
sudo apt-get install -y default-jre-headless wget
```

### 3.2 Download and initialize the Minecraft server JAR (`1.11.2`)

```bash
cd /home/minecraft

sudo wget https://launcher.mojang.com/v1/objects/d0d0fe2b1dc6ab4c65554cb734270872b72dadd6/server.jar

# First run generates eula.txt and server.properties, then exits because EULA is not yet accepted
sudo java -Xmx1024M -Xms1024M -jar server.jar nogui
```

### 3.3 Accept the EULA

Inspect generated files and change `eula=false` to `eula=true`:

```bash
sudo ls -l /home/minecraft
sudo sed -i 's/eula=false/eula=true/' /home/minecraft/eula.txt
cat /home/minecraft/eula.txt
```

### 3.4 Start the Minecraft server inside a detached `screen` session

```bash
sudo apt-get install -y screen

# Start in a named screen session ('mcs')
sudo screen -S mcs java -Xmx1024M -Xms1024M -jar server.jar nogui
```

Wait until you see `Done (...)! For help, type "help"`, then detach without stopping the server:
- Press **`Ctrl+A`**, then **`D`** (or run `sudo screen -d mcs` from another shell).
- To reattach later: `sudo screen -r mcs`.

*(Keep the SSH session open for Task 5, or type `exit` if returning later.)*

---

## Task 4: Allow Client Traffic (`tcp:25565`)

Run this from your **Cloud Shell / local terminal** (outside the VM SSH session) to create the `minecraft-rule` firewall rule:

```bash
gcloud compute firewall-rules create minecraft-rule \
  --network=default \
  --direction=INGRESS \
  --action=ALLOW \
  --rules=tcp:25565 \
  --source-ranges=0.0.0.0/0 \
  --target-tags=minecraft-server
```

Verify the firewall rule and confirm `mc-server`'s external IP:

```bash
gcloud compute firewall-rules describe minecraft-rule
echo "Test Minecraft server at IP: $STATIC_IP (port 25565)"
```

You can verify server reachability with [Minecraft Server Status](https://mcsrvstat.us/) or [Dinnerbone Server Status](https://dinnerbone.com/minecraft/tools/status/) using `$STATIC_IP`.

---

## Task 5: Schedule Regular Backups to Cloud Storage

> **Where to run:** Unless noted otherwise, run Steps **5.1–5.4** inside the **`mc-server` SSH session** (`gcloud compute ssh mc-server --zone="$ZONE"`).

### 5.1 Create a globally unique Cloud Storage bucket

Use your project ID (from the Compute Engine metadata server) for `YOUR_BUCKET_NAME`:

```bash
export YOUR_BUCKET_NAME="$(curl -s -H 'Metadata-Flavor: Google' http://metadata.google.internal/computeMetadata/v1/project/project-id)"
echo "YOUR_BUCKET_NAME=$YOUR_BUCKET_NAME"

# Persist variable in ~/.profile as noted in the lab
echo "YOUR_BUCKET_NAME=$YOUR_BUCKET_NAME" >> ~/.profile

gcloud storage buckets create "gs://${YOUR_BUCKET_NAME}-minecraft-backup"
```

### 5.2 Create `/home/minecraft/backup.sh`

> **Tip:** Writing `${YOUR_BUCKET_NAME}` expanded into `backup.sh` ensures the script works reliably both interactively (`sudo`) and when executed by `cron` under `root`. Always verify `cat /home/minecraft/backup.sh` shows your real bucket name (not `gs://-minecraft-backup/`).

```bash
cd /home/minecraft

sudo tee /home/minecraft/backup.sh > /dev/null << EOF
#!/bin/bash
screen -r mcs -X stuff '/save-all\n/save-off\n'
/usr/bin/gcloud storage cp -R \${BASH_SOURCE%/*}/world gs://${YOUR_BUCKET_NAME}-minecraft-backup/\$(date "+%Y%m%d-%H%M%S")-world
screen -r mcs -X stuff '/save-on\n'
EOF

sudo chmod 755 /home/minecraft/backup.sh
cat /home/minecraft/backup.sh
```

### 5.3 Test the backup script

```bash
sudo /home/minecraft/backup.sh
```

Verify the timestamped `world` backup folder appears in Cloud Storage:

```bash
gcloud storage ls "gs://${YOUR_BUCKET_NAME}-minecraft-backup/"
```

### 5.4 Schedule a `cron` job (every 4 hours)

Append `0 */4 * * * /home/minecraft/backup.sh` to root's crontab without opening an interactive editor:

```bash
(sudo crontab -l 2>/dev/null; echo "0 */4 * * * /home/minecraft/backup.sh") | sudo crontab -
sudo crontab -l
```

*(Alternative: If you prefer running Steps 5.2–5.4 directly from your **local / Cloud Shell** prompt without opening an interactive SSH session, keep the outer `--command` single-quoted so `#!/bin/bash` does not trigger bash history expansion on `!`:)*

```bash
gcloud compute ssh mc-server --zone="$ZONE" --command='
sudo tee /home/minecraft/backup.sh > /dev/null << "EOF"
#!/bin/bash
screen -r mcs -X stuff "/save-all\n/save-off\n"
/usr/bin/gcloud storage cp -R ${BASH_SOURCE%/*}/world gs://'"${PROJECT_ID}"'-minecraft-backup/$(date "+%Y%m%d-%H%M%S")-world
screen -r mcs -X stuff "/save-on\n"
EOF
sudo chmod 755 /home/minecraft/backup.sh
cat /home/minecraft/backup.sh
sudo /home/minecraft/backup.sh
(sudo crontab -l 2>/dev/null | grep -v "/home/minecraft/backup.sh"; echo "0 */4 * * * /home/minecraft/backup.sh") | sudo crontab -
sudo crontab -l
'
```

---

## Task 6: Server Maintenance & Startup/Shutdown Metadata Scripts

### 6.1 Gracefully stop the Minecraft server and stop the VM

Inside the `mc-server` SSH session, send `/stop` to the `mcs` `screen` session and exit:

```bash
sudo screen -r mcs -X stuff '/stop\n'
exit
```

*(Or from your **Cloud Shell / local terminal** if you already exited SSH: `gcloud compute ssh mc-server --zone="$ZONE" --command="sudo screen -r mcs -X stuff '/stop\n'"`.)*

From your **Cloud Shell / local terminal**, stop the `mc-server` VM:

```bash
gcloud compute instances stop mc-server --zone="$ZONE"
```

### 6.2 Add `startup-script-url` and `shutdown-script-url` metadata

Attach the lab's startup and shutdown scripts to `mc-server` so the disk mounts and Minecraft starts/stops automatically on VM boot/shutdown:

```bash
gcloud compute instances add-metadata mc-server \
  --zone="$ZONE" \
  --metadata=startup-script-url=https://storage.googleapis.com/cloud-training/archinfra/mcserver/startup.sh,shutdown-script-url=https://storage.googleapis.com/cloud-training/archinfra/mcserver/shutdown.sh
```

Verify the metadata was applied:

```bash
gcloud compute instances describe mc-server --zone="$ZONE" \
  --format="yaml(status,metadata.items)"
```

*(Optional: Start the VM again to verify automated startup via `gcloud compute instances start mc-server --zone="$ZONE"`.)*

---

## Task 7: Review Summary

| Component | Name / Value | Purpose |
| :--- | :--- | :--- |
| **Compute Engine VM** | `mc-server` (`e2-medium`, `us-east1-c`, Debian 12) | Hosts the headless Java Minecraft server |
| **Static External IP** | `mc-server-ip` (`us-east1`) | Keeps client connection IP consistent across VM stops/starts |
| **Persistent Data Disk** | `minecraft-disk` (50 GB SSD, `/home/minecraft`) | High-performance storage for Minecraft world data |
| **Firewall Rule** | `minecraft-rule` (`tcp:25565`, tag `minecraft-server`) | Allows Minecraft clients to connect |
| **Backup Bucket & Cron** | `gs://<BUCKET>-minecraft-backup` (`0 */4 * * *`) | Pauses world auto-save, copies `world/`, resumes auto-save |
| **Maintenance Metadata** | `startup-script-url`, `shutdown-script-url` | Auto-mounts disk & starts/stops Minecraft in `screen` |

---

## Optional Cleanup

If you want to tear down resources manually outside a temporary lab:

```bash
# Delete the VM instance
gcloud compute instances delete mc-server --zone="$ZONE" --quiet

# Delete the persistent disk (auto-delete=no) and static IP
gcloud compute disks delete minecraft-disk --zone="$ZONE" --quiet
gcloud compute addresses delete mc-server-ip --region="$REGION" --quiet

# Delete the firewall rule
gcloud compute firewall-rules delete minecraft-rule --quiet

# Delete the Cloud Storage backup bucket and contents
gcloud storage rm -r "gs://${PROJECT_ID}-minecraft-backup"
```
