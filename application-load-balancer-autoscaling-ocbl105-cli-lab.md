# Configure an Application Load Balancer with Autoscaling (OCBL105) — GUI & CLI Guide

This document provides the complete end-to-end **Google Cloud Console (GUI)** and **`gcloud` CLI** Method of Procedure (MOP) and architecture notes for **OCBL105: Configure an Application Load Balancer with Autoscaling**—covering health check firewall rules, Cloud Router + Cloud NAT for private-only backend VMs, creating a custom Apache web server image (`mywebserver`), building an instance template and two regional Managed Instance Groups (`us-1-mig` and `notus-1-mig`) with autoscaling and autohealing, deploying a Global External Application Load Balancer (`http-lb`) with IPv4 + IPv6 frontends, and stress-testing global failover and autoscaling.

---

## Lab Architecture Diagram

```mermaid
flowchart LR
    C4["Client IPv4 or Stress Test VM"] -->|Anycast HTTP port 80| FR4["Forwarding Rule IPv4"]
    C6["Client IPv6"] -->|Anycast HTTP port 80| FR6["Forwarding Rule IPv6"]
    FR4 --> PROXY["Target HTTP Proxy and URL Map http-lb"]
    FR6 --> PROXY
    PROXY --> BS["Backend Service http-backend"]

    BS -->|Rate 50 RPS max| MIG1["MIG us-1-mig in Region 1 (min 1, max 2)"]
    BS -->|Utilization 80 pct max| MIG2["MIG notus-1-mig in Region 2 (min 1, max 2)"]

    HC["Google Health Check Probes (130.211.0.0/22, 35.191.0.0/16)"] -->|Allowed by fw-allow-health-checks| MIG1
    HC -->|Allowed by fw-allow-health-checks| MIG2

    MIG1 -->|Outbound updates only| NAT["Cloud NAT nat-config via nat-router-us1"]
```

---

## Prerequisites & Environment Setup

Set your lab project ID and assigned regions/zones before running the CLI commands below (replace placeholders with your Qwiklabs values):

```bash
export PROJECT_ID="qwiklabs-gcp-04-5a7fbeace953"
export REGION_1="us-east1"
export ZONE_1="us-east1-c"
export REGION_2="asia-southeast1"
export STRESS_ZONE="us-east1-b"

gcloud config set project "$PROJECT_ID"
```

*(If running in Cloud Shell, `$DEVSHELL_PROJECT_ID` is already set, so you can run `export PROJECT_ID="$DEVSHELL_PROJECT_ID"`.)*

### Pre-Flight Status Checks

```bash
gcloud auth list
gcloud config list
gcloud services list --enabled --filter="config.name:compute"
```

---

## Task 1: Configure a Health Check Firewall Rule (`fw-allow-health-checks`)

### Why these IP ranges?
Google Cloud's centralized health-check probers connect from **`130.211.0.0/22`** and **`35.191.0.0/16`**. Because VPCs block inbound traffic by default (`deny-all-ingress`), you must explicitly allow TCP port `80` from those two ranges to VMs tagged `allow-health-checks`—otherwise the load balancer marks every backend `UNHEALTHY` and drops traffic.

### GUI (Cloud Console)
1. Go to **Navigation menu → VPC network → Firewall → Create Firewall Rule**.
2. Set:
   - **Name:** `fw-allow-health-checks`
   - **Network:** `default`
   - **Targets:** `Specified target tags` → **Target tags:** `allow-health-checks`
   - **Source filter:** `IPv4 ranges` → **Source IPv4 ranges:** `130.211.0.0/22`, `35.191.0.0/16`
   - **Protocols and ports:** `Specified protocols and ports` → **tcp:** `80`
3. Click **Create**.

### CLI (`gcloud`)

```bash
gcloud compute firewall-rules create fw-allow-health-checks \
  --network=default \
  --action=ALLOW \
  --direction=INGRESS \
  --source-ranges=130.211.0.0/22,35.191.0.0/16 \
  --target-tags=allow-health-checks \
  --rules=tcp:80
```

---

## Task 2: Create a Cloud NAT Configuration Using Cloud Router

### Why Cloud NAT?
Backend VMs in this lab have **no external IP addresses** (`--no-address`), reducing public attack surface and saving external IP costs. **Cloud NAT** (backed by a regional **Cloud Router**) lets those private-only VMs initiate outbound connections (e.g., `apt-get update` during image setup) without allowing unsolicited inbound internet traffic.

### GUI (Cloud Console)
1. Search for **Network services** → **Cloud NAT → Get started**.
2. Set:
   - **Gateway name:** `nat-config`
   - **Network:** `default`
   - **Region:** `Region 1`
   - **Cloud Router:** **Create new router** → **Name:** `nat-router-us1` → **Create**.
3. Click **Create** and wait until **Status** is **Running**.

### CLI (`gcloud`)

```bash
# 1. Create the Cloud Router in Region 1
gcloud compute routers create nat-router-us1 \
  --network=default \
  --region="$REGION_1"

# 2. Create the Cloud NAT gateway on that router
gcloud compute routers nats create nat-config \
  --router=nat-router-us1 \
  --region="$REGION_1" \
  --auto-allocate-nat-external-ips \
  --nat-all-subnet-ip-ranges
```

Verify Cloud NAT status:

```bash
gcloud compute routers nats describe nat-config \
  --router=nat-router-us1 \
  --region="$REGION_1"
```

---

## Task 3: Create a Custom Web Server Image (`mywebserver`)

### Why a custom image?
Installing Apache at runtime via startup script works, but baking Apache into a **custom image** makes MIG autoscaling boot new backend VMs much faster and guarantees identical software versions across regions.

### GUI (Cloud Console)
1. **Create VM `webserver`:**
   - Go to **Compute Engine → VM instances → Create Instance**.
   - **Name:** `webserver`, **Region:** `Region 1`, **Zone:** `Zone 1`.
   - **OS and storage → Change → Show Advanced Configuration → Deletion rule:** `Keep boot disk` → **Select**.
   - **Networking → Network tags:** `allow-health-checks`; **Network interfaces → default → External IPv4 address:** `None` → **Done → Create**.
2. **Install & enable Apache:**
   - Click **SSH** on `webserver`, then run `sudo apt-get update && sudo apt-get install -y apache2`, `sudo service apache2 start`, `curl localhost`, and `sudo systemctl enable apache2`.
   - In Console, select `webserver` → **More actions (`⋮`) → Reset**, then SSH back in and verify `sudo service apache2 status` shows active/started.
3. **Delete VM (keeping disk) & create image:**
   - Verify **Boot disk → When deleting instance** is `Keep disk`, then delete `webserver`.
   - Go to **Compute Engine → Storage → Images → Create image**: **Name:** `mywebserver`, **Source:** `Disk`, **Source disk:** `webserver` → **Create**.

### CLI (`gcloud`)

#### 3.1 Create `webserver` with no external IP and `Keep boot disk`

```bash
gcloud compute instances create webserver \
  --zone="$ZONE_1" \
  --image-family=debian-12 \
  --image-project=debian-cloud \
  --no-boot-disk-auto-delete \
  --tags=allow-health-checks \
  --no-address
```

#### 3.2 Install Apache, enable on boot, reset, and verify

Use `--tunnel-through-iap` to SSH because `webserver` has no external IP:

```bash
gcloud compute ssh webserver --zone="$ZONE_1" --tunnel-through-iap --command="
sudo apt-get update && sudo apt-get install -y apache2
sudo service apache2 start
curl -s localhost | head -n 10
sudo systemctl enable apache2
"

# Reset the VM to test that Apache starts automatically on boot
gcloud compute instances reset webserver --zone="$ZONE_1"
```

Wait ~30 seconds for reboot, then verify Apache is running:

```bash
gcloud compute ssh webserver --zone="$ZONE_1" --tunnel-through-iap \
  --command="sudo service apache2 status"
```

#### 3.3 Delete `webserver` (keeping its boot disk) and create the `mywebserver` image

```bash
# Confirm autoDelete is False on the boot disk, then delete the VM
gcloud compute instances describe webserver --zone="$ZONE_1" \
  --format="yaml(disks[].autoDelete,disks[].source)"

gcloud compute instances delete webserver --zone="$ZONE_1" --quiet

# Create custom image from the preserved disk
gcloud compute images create mywebserver \
  --source-disk=webserver \
  --source-disk-zone="$ZONE_1"

gcloud compute images list --no-standard-images
```

*(Optional: Now that `mywebserver` is created, you can delete the source disk `gcloud compute disks delete webserver --zone="$ZONE_1" --quiet`.)*

---

## Task 4: Create Instance Template, Health Check, and Two MIGs

### GUI (Cloud Console)
1. **Instance template (`mywebserver-template`):**
   - **Compute Engine → Instance templates → Create Instance Template**.
   - **Name:** `mywebserver-template`, **Location:** `Global`, **Series:** `E2`, **Machine type:** `e2-micro`.
   - **Boot disk → Change → Custom images** → select project ID & **`mywebserver`** → **Select**.
   - **Advanced options → Networking → Network tags:** `allow-health-checks`; **External IPv4:** `None` → **Done → Create**.
2. **Health check (`http-health-check`):**
   - **Compute Engine → Health checks → Create health check**: **Name:** `http-health-check`, **Protocol:** `HTTP`, **Port:** `80` → **Create**.
3. **Managed Instance Group 1 (`us-1-mig`):**
   - **Compute Engine → Instance groups → Create Instance Group**.
   - **Name:** `us-1-mig`, **Instance template:** `mywebserver-template`, **Location:** `Multiple zones`, **Region:** `Region 1`.
   - **Autoscaling:** Min `1`, Max `2`; **Signal type:** `HTTP load balancing utilization`, **Target:** `80` → **Done**; **Initialization period:** `60` seconds.
   - **Autohealing:** **Health check:** `http-health-check`, **Initial delay:** `60` → **Create → Confirm**.
4. **Managed Instance Group 2 (`notus-1-mig`):**
   - Repeat the exact same steps for **`notus-1-mig`** in **`Region 2`**.

### CLI (`gcloud`)

#### 4.1 Create `mywebserver-template` and `http-health-check`

```bash
gcloud compute instance-templates create mywebserver-template \
  --machine-type=e2-micro \
  --image=mywebserver \
  --image-project="$PROJECT_ID" \
  --tags=allow-health-checks \
  --no-address

gcloud compute health-checks create http http-health-check --port=80
```

#### 4.2 Create `us-1-mig` (Region 1) and `notus-1-mig` (Region 2) with autoscaling & named ports

```bash
# Region 1 MIG
gcloud compute instance-groups managed create us-1-mig \
  --template=mywebserver-template \
  --size=1 \
  --region="$REGION_1" \
  --health-check=http-health-check \
  --initial-delay=60

gcloud compute instance-groups managed set-autoscaling us-1-mig \
  --region="$REGION_1" \
  --min-num-replicas=1 \
  --max-num-replicas=2 \
  --target-load-balancing-utilization=0.8 \
  --cool-down-period=60

gcloud compute instance-groups managed set-named-ports us-1-mig \
  --named-ports=http:80 \
  --region="$REGION_1"

# Region 2 MIG
gcloud compute instance-groups managed create notus-1-mig \
  --template=mywebserver-template \
  --size=1 \
  --region="$REGION_2" \
  --health-check=http-health-check \
  --initial-delay=60

gcloud compute instance-groups managed set-autoscaling notus-1-mig \
  --region="$REGION_2" \
  --min-num-replicas=1 \
  --max-num-replicas=2 \
  --target-load-balancing-utilization=0.8 \
  --cool-down-period=60

gcloud compute instance-groups managed set-named-ports notus-1-mig \
  --named-ports=http:80 \
  --region="$REGION_2"
```

Verify backend VMs are spinning up in both regions:

```bash
gcloud compute instances list
```

---

## Task 5: Configure the Global External Application Load Balancer (`http-lb`)

### Why Global External ALB (`EXTERNAL_MANAGED`) with IPv4 + IPv6?
- Traffic hits the **Google Edge POP closest to the user** over Anycast IPv4 or IPv6.
- Client IPv6 connections are **terminated at the global proxy layer** and proxied over IPv4 to your backend VMs (so backend VMs don't need IPv6).
- **`RATE` (50 RPS/instance) on `us-1-mig`** vs. **`UTILIZATION` (80% CPU) on `notus-1-mig`:** Requests stay in the closest healthy backend (`us-1-mig`) until `us-1-mig` exceeds its 50 RPS/instance capacity, at which point Google's global load balancer spills overflow traffic to `notus-1-mig`.

### GUI (Cloud Console)
1. **Network services → Load balancing → Create Load Balancer**:
   - **Application Load Balancer (HTTP/HTTPS)** → **Public facing (external)** → **Best for global workloads** → **Global external Application Load Balancer** → **Configure**.
   - **Load Balancer Name:** `http-lb`.
2. **Frontend configuration:**
   - **Frontend 1:** Protocol `HTTP`, IP version `IPv4`, IP address `Ephemeral (Automatic)`, Port `80` → **Done**.
   - Click **Add Frontend IP and Port** → **Frontend 2:** Protocol `HTTP`, IP version `IPv6`, IP address `Ephemeral (Automatic)`, Port `80` → **Done**.
3. **Backend configuration → Create a Backend Service (`http-backend`):**
   - **Name:** `http-backend`, **Backend type:** `Instance group`.
   - **Backend 1:** `us-1-mig`, Port `80`, Balancing mode **`Rate`**, Maximum RPS **`50`**, Capacity **`100`** → **Done**.
   - **Add Backend → Backend 2:** `notus-1-mig`, Port `80`, Balancing mode **`Utilization`**, Maximum backend utilization **`80`**, Capacity **`100`** → **Done**.
   - **Health Check:** `http-health-check`.
   - Check **Enable logging**, **Sample rate:** `1` → **Create → OK**.
4. Click **Review and finalize → Create**, then click **`http-lb`** and note `[LB_IP_v4]` and `[LB_IP_v6]`.

### CLI (`gcloud`)

```bash
# 1. Create the global backend service (Global External ALB = EXTERNAL_MANAGED)
gcloud compute backend-services create http-backend \
  --load-balancing-scheme=EXTERNAL_MANAGED \
  --protocol=HTTP \
  --port-name=http \
  --health-checks=http-health-check \
  --enable-logging \
  --logging-sample-rate=1.0 \
  --global

# 2. Attach us-1-mig (Rate: 50 RPS per instance)
gcloud compute backend-services add-backend http-backend \
  --instance-group=us-1-mig \
  --instance-group-region="$REGION_1" \
  --balancing-mode=RATE \
  --max-rate-per-instance=50 \
  --capacity-scaler=1.0 \
  --global

# 3. Attach notus-1-mig (Utilization: 80%)
gcloud compute backend-services add-backend http-backend \
  --instance-group=notus-1-mig \
  --instance-group-region="$REGION_2" \
  --balancing-mode=UTILIZATION \
  --max-utilization=0.8 \
  --capacity-scaler=1.0 \
  --global

# 4. Create URL map and Target HTTP proxy
gcloud compute url-maps create http-lb \
  --default-service=http-backend

gcloud compute target-http-proxies create http-lb-target-proxy \
  --url-map=http-lb

# 5. Create IPv4 and IPv6 global forwarding rules on port 80
#    (--ip-version=IPV4 explicitly populates ipVersion: IPV4; http-lb-forwarding-rule-2 matches Console's IPv6 naming)
gcloud compute forwarding-rules create http-lb-forwarding-rule \
  --load-balancing-scheme=EXTERNAL_MANAGED \
  --network-tier=PREMIUM \
  --global \
  --ip-version=IPV4 \
  --target-http-proxy=http-lb-target-proxy \
  --ports=80

gcloud compute forwarding-rules create http-lb-forwarding-rule-2 \
  --load-balancing-scheme=EXTERNAL_MANAGED \
  --network-tier=PREMIUM \
  --global \
  --ip-version=IPV6 \
  --target-http-proxy=http-lb-target-proxy \
  --ports=80
```

Retrieve `[LB_IP_v4]` and `[LB_IP_v6]`:

```bash
export LB_IP_v4=$(gcloud compute forwarding-rules describe http-lb-forwarding-rule \
  --global --format="value(IPAddress)")

export LB_IP_v6=$(gcloud compute forwarding-rules describe http-lb-forwarding-rule-2 \
  --global --format="value(IPAddress)")

echo "LB_IP_v4: $LB_IP_v4"
echo "LB_IP_v6: $LB_IP_v6"
```

---

## Task 6: Stress Test the Application Load Balancer

> **Check Question:** *The Application Load Balancer (HTTP) should forward traffic to the region that is closest to you.*
> **Answer:** **True**

### 6.1 Wait until the load balancer responds over HTTP

*(Global forwarding rules and backend health checks take ~3–5 minutes to propagate.)*

```bash
LB_IP="$LB_IP_v4"
RESULT=""
while [ -z "$RESULT" ]; do
  echo "Waiting for Load Balancer..."
  sleep 5
  RESULT=$(curl -m 1 -s "$LB_IP" | grep Apache)
done
echo "Load Balancer is live at http://$LB_IP"
```

You can also inspect backend health directly via CLI:

```bash
gcloud compute backend-services get-health http-backend --global
```

### 6.2 Create the `stress-test` VM and run ApacheBench (`ab`)

Create `stress-test` (`e2-micro`, `mywebserver` image, in a zone close to `REGION_1` such as `$STRESS_ZONE`)—note `mywebserver` already includes `apache2-utils` (`ab`):

```bash
gcloud compute instances create stress-test \
  --zone="$STRESS_ZONE" \
  --machine-type=e2-micro \
  --image=mywebserver \
  --image-project="$PROJECT_ID"
```

SSH into `stress-test` and generate heavy load (`500,000` requests, `1,000` concurrent):

```bash
gcloud compute ssh stress-test --zone="$STRESS_ZONE" \
  --command="ab -n 500000 -c 1000 http://${LB_IP_v4}/"
```

### 6.3 Observe Traffic Overflow & Autoscaling

- **GUI:** Open **Network services → Load balancing → `http-lb` → Monitoring** to watch traffic initially hit `us-1-mig` and then spill over to `notus-1-mig` once RPS exceeds capacity, and open **Compute Engine → Instance groups → `us-1-mig` / `notus-1-mig` → Monitoring** to watch replica counts scale up (`1` → `2`).
- **CLI:** Watch MIG instance counts scale live:
  ```bash
  gcloud compute instance-groups managed list-instances us-1-mig --region="$REGION_1"
  gcloud compute instance-groups managed list-instances notus-1-mig --region="$REGION_2"
  ```

---

## Task 7: Review & ACE Exam Study Notes

| Resource | Purpose | Key Exam Concept |
| :--- | :--- | :--- |
| **`fw-allow-health-checks`** | Allows TCP 80 from `130.211.0.0/22` & `35.191.0.0/16` | Required for GCP HTTP(S) / Proxy LB health-check probes |
| **`nat-router-us1` + `nat-config`** | Outbound internet for VMs without external IPs | Cloud NAT is regional and requires a Cloud Router; inbound still goes only through the LB |
| **`mywebserver` + `mywebserver-template`** | Pre-baked Apache image + immutable VM blueprint | Faster boot times for MIG autoscaling than startup scripts |
| **`us-1-mig` & `notus-1-mig`** | Multi-zone regional MIGs (`min 1, max 2`) | Autohealing (`http-health-check`) + Autoscaling (`HTTP load balancing utilization` = 80%) |
| **`http-lb` (`EXTERNAL_MANAGED`)** | Global Anycast HTTP ALB with IPv4 + IPv6 | Routes to closest healthy backend first, then overflows across regions; terminates IPv6 at Google's edge |

---

## Optional Cleanup

If running outside a temporary lab and you want to tear down all resources in reverse dependency order:

```bash
# 1. Delete forwarding rules, target HTTP proxy, URL map, and backend service
gcloud compute forwarding-rules delete http-lb-forwarding-rule http-lb-forwarding-rule-2 --global --quiet
gcloud compute target-http-proxies delete http-lb-target-proxy --quiet
gcloud compute url-maps delete http-lb --quiet
gcloud compute backend-services delete http-backend --global --quiet

# 2. Delete stress-test VM, MIGs, health check, instance template, and custom image
gcloud compute instances delete stress-test --zone="$STRESS_ZONE" --quiet
gcloud compute instance-groups managed delete us-1-mig --region="$REGION_1" --quiet
gcloud compute instance-groups managed delete notus-1-mig --region="$REGION_2" --quiet
gcloud compute health-checks delete http-health-check --quiet
gcloud compute instance-templates delete mywebserver-template --quiet
gcloud compute images delete mywebserver --quiet

# 3. Delete Cloud NAT, Cloud Router, and firewall rule
gcloud compute routers nats delete nat-config --router=nat-router-us1 --region="$REGION_1" --quiet
gcloud compute routers delete nat-router-us1 --region="$REGION_1" --quiet
gcloud compute firewall-rules delete fw-allow-health-checks --quiet
```
