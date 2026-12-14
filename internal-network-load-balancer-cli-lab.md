# Configure an Internal Network Load Balancer — GUI & CLI Guide

This document provides the complete end-to-end **Google Cloud Console (GUI)** and **`gcloud` CLI** Method of Procedure (MOP), architecture diagram, and study notes for **Configure an Internal Network Load Balancer**—covering exploring `my-internal-app` (`subnet-a` & `subnet-b`), configuring internal client and health-check firewall rules, setting up Cloud Router + Cloud NAT for private-only backend VMs, initializing pre-provisioned MIG backends (`instance-group-1` and `instance-group-2`), deploying a `utility-vm` (`10.10.20.50`), configuring a Regional Internal Passthrough Network Load Balancer (`my-ilb` at `10.10.30.5`), and verifying multi-zone load balancing.

---

## Lab Architecture Diagram

![Internal Network Load Balancer Architecture Diagram](images/internal-network-load-balancer-diagram.png)

### Component & Traffic Flow Diagram (Mermaid)

```mermaid
flowchart TB
    subgraph VPC["VPC Network: my-internal-app (Region: us-west1)"]
        direction LR

        subgraph SUB_A["subnet-a (10.10.20.0/24)"]
            UVM["utility-vm (10.10.20.50, us-west1-a)"]
            MIG1["MIG: instance-group-1 (10.10.20.2, us-west1-b, tag: backend-service)"]
        end

        subgraph SUB_B["subnet-b (10.10.30.0/24)"]
            FR["Forwarding Rule: my-ilb-forwarding-rule (VIP: 10.10.30.5, TCP:80)"]
            MIG2["MIG: instance-group-2 (10.10.30.2, us-west1-c, tag: backend-service)"]
        end

        BS["Regional Backend Service: my-ilb (INTERNAL, TCP) + my-ilb-health-check (TCP:80)"]
        NAT["Cloud NAT: nat-config via Cloud Router: nat-router-us-west1"]

        UVM -->|"1. TCP:80 to VIP 10.10.30.5"| FR
        FR -->|"2. Passthrough (preserves client IP 10.10.20.50)"| BS
        BS -->|"3a. Allowed by fw-allow-lb-access (10.10.0.0/16)"| MIG1
        BS -->|"3b. Allowed by fw-allow-lb-access (10.10.0.0/16)"| MIG2
        MIG1 -->|"Outbound apt/wget updates"| NAT
        MIG2 -->|"Outbound apt/wget updates"| NAT
    end

    HC["Google Health Check Probers (130.211.0.0/22, 35.191.0.0/16)"] -->|"TCP:80 via fw-allow-health-checks"| MIG1
    HC -->|"TCP:80 via fw-allow-health-checks"| MIG2
```

---

## Prerequisites & Environment Setup

Set your lab project ID, assigned region, and the three zones (`ZONE_1` for `instance-group-1`, `ZONE_2` for `instance-group-2`, and `ZONE_3` for `utility-vm`) before running any CLI commands:

```bash
export PROJECT_ID="qwiklabs-gcp-01-ae591af6260d"   # Replace with your lab Project ID
export REGION="us-west1"
export ZONE_1="us-west1-b"
export ZONE_2="us-west1-c"
export ZONE_3="us-west1-a"

gcloud config set project "$PROJECT_ID"
gcloud config set compute/region "$REGION"
```

*(If running in Cloud Shell, `$DEVSHELL_PROJECT_ID` is already set, so you can run `export PROJECT_ID="$DEVSHELL_PROJECT_ID"`.)*

### Pre-Flight Status Checks

```bash
gcloud auth list
gcloud config list
gcloud compute networks subnets list --network=my-internal-app
gcloud compute instances list
```

---

## Task 1: Configure Internal Traffic & Health Check Firewall Rules

### Why both firewall rules are required
- **`fw-allow-lb-access` (`10.10.0.0/16`):** An **Internal Passthrough Network Load Balancer** forwards packets directly to backend VMs **without proxying or rewriting the source IP**. Backend VMs see the **client's actual internal IP** (`10.10.20.50` from `10.10.0.0/16`), not the load balancer VIP (`10.10.30.5`), so your firewall must allow `10.10.0.0/16` directly to VMs tagged `backend-service`.
- **`fw-allow-health-checks` (`130.211.0.0/22`, `35.191.0.0/16`):** Google Cloud's centralized health-check probers connect from these two ranges to verify TCP port `80` on `backend-service` instances.

### GUI (Cloud Console)
1. **Explore VPC & existing firewall rules:**
   - Go to **Navigation menu → VPC network → VPC networks** and inspect `my-internal-app` (`subnet-a`: `10.10.20.0/24`, `subnet-b`: `10.10.30.0/24` in `us-west1`).
   - Go to **VPC network → Firewall** and note the pre-configured ICMP/SSH rules (`app-allow-icmp`, `app-allow-ssh` / `app-allow-ssh-rdp`).
2. **Create `fw-allow-lb-access`:** Click **Create firewall rule**:
   - **Name:** `fw-allow-lb-access`
   - **Network:** `my-internal-app`
   - **Targets:** `Specified target tags` → **Target tags:** `backend-service`
   - **Source filter:** `IPv4 ranges` → **Source IPv4 ranges:** `10.10.0.0/16`
   - **Protocols and ports:** `Allow all`
   - Click **Create**.
3. **Create `fw-allow-health-checks`:** Click **Create firewall rule**:
   - **Name:** `fw-allow-health-checks`
   - **Network:** `my-internal-app`
   - **Targets:** `Specified target tags` → **Target tags:** `backend-service`
   - **Source filter:** `IPv4 ranges` → **Source IPv4 ranges:** `130.211.0.0/22` and `35.191.0.0/16`
   - **Protocols and ports:** `Specified protocols and ports` → check **tcp** and enter `80`
   - Click **Create**.

### CLI (`gcloud`)

```bash
# Inspect existing network, subnets, and pre-created firewall rules
gcloud compute networks subnets list --network=my-internal-app
gcloud compute firewall-rules list --filter="network=my-internal-app"

# 1. Allow internal traffic from 10.10.0.0/16 to backend-service VMs
gcloud compute firewall-rules create fw-allow-lb-access \
  --network=my-internal-app \
  --action=ALLOW \
  --direction=INGRESS \
  --source-ranges=10.10.0.0/16 \
  --target-tags=backend-service \
  --rules=all

# 2. Allow Google Cloud health check probes on TCP port 80
gcloud compute firewall-rules create fw-allow-health-checks \
  --network=my-internal-app \
  --action=ALLOW \
  --direction=INGRESS \
  --source-ranges=130.211.0.0/22,35.191.0.0/16 \
  --target-tags=backend-service \
  --rules=tcp:80
```

---

## Task 2: Create a NAT Configuration Using Cloud Router

### Why Cloud NAT?
The backend VMs in `instance-group-1` and `instance-group-2` have **no external IP addresses**. When their startup script installs Apache and PHP (`apt-get update` / `apt-get install`) and downloads `index.php`, they need **Cloud NAT** on `my-internal-app` to make outbound internet requests while blocking unsolicited inbound internet traffic.

### GUI (Cloud Console)
1. In the Cloud Console top search bar, type **Network services** → select **Network services**, then click **Cloud NAT** in the left menu.
2. Click **Get started** to configure a NAT gateway:
   - **Gateway name:** `nat-config`
   - **Network:** `my-internal-app`
   - **Region:** `us-west1` (your assigned `$REGION`)
3. Under **Cloud Router**, click **Create new router**:
   - **Name:** `nat-router-us-west1` (`nat-router-<REGION>`)
   - Click **Create**.
4. Back in **Create Cloud NAT gateway**, click **Create** and wait until **Status** changes to **Running**.

### CLI (`gcloud`)

```bash
# 1. Create the Cloud Router
gcloud compute routers create "nat-router-${REGION}" \
  --network=my-internal-app \
  --region="$REGION"

# 2. Create the Cloud NAT gateway for all subnet IP ranges in the region
gcloud compute routers nats create nat-config \
  --router="nat-router-${REGION}" \
  --region="$REGION" \
  --auto-allocate-nat-external-ips \
  --nat-all-subnet-ip-ranges

# 3. Verify NAT configuration and active VM NAT port mappings
gcloud compute routers nats describe nat-config \
  --router="nat-router-${REGION}" \
  --region="$REGION"

gcloud compute routers get-nat-mapping-info "nat-router-${REGION}" \
  --region="$REGION"
```

---

## Task 3: Initialize Backend Instances & Create `utility-vm`

At lab startup, Google Cloud pre-provisions two instance templates and two Managed Instance Groups (`instance-group-1` in `us-west1-b` / `subnet-a` and `instance-group-2` in `us-west1-c` / `subnet-b`). Because Cloud NAT did not exist when those VMs first booted, you re-run their startup script now.

### 3.1 Re-run the startup script on `instance-group-1` and `instance-group-2` VMs

#### GUI (Cloud Console)
1. Go to **Navigation menu → Compute Engine → VM instances**.
2. Click **SSH** next to the `instance-group-1-*` VM (click **Authorize** if prompted for SSH-in-browser).
3. Run:
   ```bash
   sudo google_metadata_script_runner startup
   ```
4. Wait for `Finished running startup scripts.`, then close the SSH window.
5. Repeat steps 2–4 for the `instance-group-2-*` VM.

#### CLI (`gcloud`)

```bash
# Optional: inspect pre-configured instance templates and managed instance groups
gcloud compute instance-templates list
gcloud compute instance-groups managed list

# Re-run the startup script on every instance-group-1 and instance-group-2 VM via IAP SSH
for row in $(gcloud compute instances list \
  --filter="name~'^instance-group-[12]'" \
  --format="csv[no-heading](name,zone.basename())"); do
  VM_NAME="${row%%,*}"
  VM_ZONE="${row##*,}"
  echo "Running startup script on $VM_NAME ($VM_ZONE)..."
  gcloud compute ssh "$VM_NAME" --zone="$VM_ZONE" --tunnel-through-iap --quiet \
    --command="sudo google_metadata_script_runner startup"
done
```

### 3.2 Create `utility-vm` (`10.10.20.50` in `subnet-a`, no external IP)

#### GUI (Cloud Console)
1. Go to **Compute Engine → VM instances → Create instance**.
2. Under **Machine configuration**:
   - **Name:** `utility-vm`
   - **Region:** `us-west1` (`$REGION`)
   - **Zone:** `us-west1-a` (`$ZONE_3`)
   - **Series:** `E2`
   - **Machine type:** `e2-medium (2 vCPU, 4 GB memory)`
3. Under **OS and storage**:
   - Verify **Image** is **Debian GNU/Linux 12 (bookworm)** (if not, click **Change** and select it).
4. Under **Networking → Network interfaces**, edit the default interface:
   - **Network:** `my-internal-app`
   - **Subnetwork:** `subnet-a`
   - **Primary internal IPv4 address:** `Ephemeral (Custom)` → **Custom ephemeral IP address:** `10.10.20.50`
   - **External IPv4 address:** `None`
   - Click **Done**.
5. Click **Create**.

#### CLI (`gcloud`)

```bash
gcloud compute instances create utility-vm \
  --zone="$ZONE_3" \
  --machine-type=e2-medium \
  --image-family=debian-12 \
  --image-project=debian-cloud \
  --subnet=subnet-a \
  --private-network-ip=10.10.20.50 \
  --no-address
```

### 3.3 Verify direct HTTP connectivity to both backend VMs

Check the internal IPs of your backend VMs (typically `10.10.20.2` and `10.10.30.2`):

```bash
gcloud compute instances list \
  --format="table(name,zone.basename(),networkInterfaces[0].networkIP,networkInterfaces[0].accessConfigs[0].natIP,status)"
```

#### GUI (Cloud Console)
1. On **Compute Engine → VM instances**, click **SSH** next to `utility-vm`.
2. Run:
   ```bash
   curl 10.10.20.2
   curl 10.10.30.2
   exit
   ```

#### CLI (`gcloud`)

```bash
gcloud compute ssh utility-vm --zone="$ZONE_3" --tunnel-through-iap --quiet --command="
curl -s 10.10.20.2
echo
echo '---'
curl -s 10.10.30.2
echo
"
```

**Expected output:**
```html
<h1>Internal Load Balancing Lab</h1><h2>Client IP</h2>Your IP address : 10.10.20.50<h2>Hostname</h2>Server Hostname: instance-group-1-xxxx<h2>Server Location</h2>Region and Zone: us-west1-b
---
<h1>Internal Load Balancing Lab</h1><h2>Client IP</h2>Your IP address : 10.10.20.50<h2>Hostname</h2>Server Hostname: instance-group-2-xxxx<h2>Server Location</h2>Region and Zone: us-west1-c
```

> **Check Question:** *Which of these fields identify the location of the backend?*
> **Answer:** **`Server Location`** *(displays `Region and Zone: us-west1-b` vs `us-west1-c`, confirming which MIG handles each request when testing the load balancer in Task 5)*.

---

## Task 4: Configure the Internal Network Load Balancer (`my-ilb`)

### How Internal Passthrough NLB Differs from Application LB
- **Layer 4 Passthrough (`INTERNAL`):** There is **no** URL map and **no** target HTTP proxy. The regional internal forwarding rule (`10.10.30.5`) sends TCP packets directly to the regional backend service (`my-ilb`), preserving `utility-vm`'s source IP (`10.10.20.50`).
- **GUI vs. CLI mapping:** In the Cloud Console wizard, creating the load balancer provisions the health check, backend service, static IP, and forwarding rule together. In `gcloud`, you create each component explicitly in order.

### GUI (Cloud Console)
1. **Start configuration:**
   - Search **Network services** → **Load balancing → + Create load balancer**.
   - **Type of load balancer:** `Network Load Balancer (TCP/UDP/SSL)` → **Next**.
   - **Proxy or passthrough:** `Passthrough load balancer` → **Next**.
   - **Public facing or internal:** `Internal` → **Next** → **Configure**.
   - **Load Balancer name:** `my-ilb`
   - **Region:** `us-west1` (`$REGION`)
   - **Network:** `my-internal-app`
2. **Backend configuration:**
   - **Instance group:** `instance-group-1 (us-west1-b)` → **Done**.
   - Click **Add a backend** → **Instance group:** `instance-group-2 (us-west1-c)` → **Done**.
   - **Health check → Create a health check:**
     - **Name:** `my-ilb-health-check`
     - **Protocol:** `TCP` | **Port:** `80`
     - **Check interval:** `10 sec` | **Timeout:** `5 sec`
     - **Healthy threshold:** `2` | **Unhealthy threshold:** `3`
     - Click **Create**.
   - Confirm a blue checkmark appears next to **Backend configuration**.
3. **Frontend configuration:**
   - **Subnetwork:** `subnet-b`
   - **Internal IP purpose → IP address → Create IP address:**
     - **Name:** `my-ilb-ip`
     - **Static IP address:** `Let me choose` → **Custom IP address:** `10.10.30.5`
     - Click **Reserve**.
   - **Ports → Port number:** `80` → **Done**.
4. **Review and finalize:** Verify Backend and Frontend settings, then click **Create**.

### CLI (`gcloud`)

```bash
# 1. Create the regional TCP health check
gcloud compute health-checks create tcp my-ilb-health-check \
  --region="$REGION" \
  --port=80 \
  --check-interval=10s \
  --timeout=5s \
  --healthy-threshold=2 \
  --unhealthy-threshold=3

# 2. Create the regional Internal Passthrough backend service
gcloud compute backend-services create my-ilb \
  --load-balancing-scheme=INTERNAL \
  --protocol=TCP \
  --region="$REGION" \
  --health-checks=my-ilb-health-check \
  --health-checks-region="$REGION"

# 3. Add both zonal managed instance groups
gcloud compute backend-services add-backend my-ilb \
  --region="$REGION" \
  --instance-group=instance-group-1 \
  --instance-group-zone="$ZONE_1"

gcloud compute backend-services add-backend my-ilb \
  --region="$REGION" \
  --instance-group=instance-group-2 \
  --instance-group-zone="$ZONE_2"

# 4. Reserve the static internal VIP (10.10.30.5) in subnet-b
gcloud compute addresses create my-ilb-ip \
  --region="$REGION" \
  --subnet=subnet-b \
  --addresses=10.10.30.5

# 5. Create the internal forwarding rule pointing directly to the backend service
gcloud compute forwarding-rules create my-ilb-forwarding-rule \
  --region="$REGION" \
  --load-balancing-scheme=INTERNAL \
  --ip-version=IPV4 \
  --network=my-internal-app \
  --subnet=subnet-b \
  --address=my-ilb-ip \
  --ip-protocol=TCP \
  --ports=80 \
  --backend-service=my-ilb \
  --backend-service-region="$REGION"
```

Verify backend health (`HEALTHY` on both VMs) and the forwarding rule:

```bash
gcloud compute backend-services get-health my-ilb --region="$REGION"
gcloud compute forwarding-rules describe my-ilb-forwarding-rule --region="$REGION"
```

---

## Task 5: Test the Internal Network Load Balancer

### GUI (Cloud Console)
1. Go to **Compute Engine → VM instances** and click **SSH** next to `utility-vm`.
2. Send multiple HTTP requests to the Internal Load Balancer VIP `10.10.30.5`:
   ```bash
   curl 10.10.30.5
   curl 10.10.30.5; curl 10.10.30.5; curl 10.10.30.5; curl 10.10.30.5; curl 10.10.30.5
   ```

### CLI (`gcloud`)

```bash
gcloud compute ssh utility-vm --zone="$ZONE_3" --tunnel-through-iap --quiet --command="
for i in \$(seq 1 10); do
  echo \"=== Request \$i ===\"
  curl -s 10.10.30.5 | tr '\n' ' '
  echo
done
"
```

**Expected result:**
- `Client IP` remains **`10.10.20.50`** (`utility-vm`'s IP, preserved by the Passthrough NLB).
- `Server Location` and `Server Hostname` alternate between `instance-group-1-*` (**`us-west1-b`**) and `instance-group-2-*` (**`us-west1-c`**).

---

## ACE Exam Study Notes & Troubleshooting

| Concept | Internal Passthrough NLB (`INTERNAL`) | Global External ALB (`EXTERNAL_MANAGED`) |
| :--- | :--- | :--- |
| **OSI Layer & Proxy** | **Layer 4 Passthrough** (no proxy; preserves client source IP) | **Layer 7 Proxy** (terminates HTTP/HTTPS at edge POPs; replaces client IP with proxy IP) |
| **Scope** | **Regional** (backends & VIP in one region; add `--allow-global-access` for clients in other regions of the same VPC) | **Global** (Anycast IP across regions) |
| **GCP Components** | Forwarding Rule → Regional Backend Service → MIGs | Forwarding Rule → Target Proxy → URL Map → Backend Service → MIGs |
| **Firewall Needs** | Must allow **client IP range** (`10.10.0.0/16`) + health checks (`130.211.0.0/22`, `35.191.0.0/16`) | Only needs health-check/proxy ranges (`130.211.0.0/22`, `35.191.0.0/16`) on backend VMs |

### Common Pitfalls
- **All backends show `UNHEALTHY`:** Verify `fw-allow-health-checks` allows `130.211.0.0/22` and `35.191.0.0/16` on `tcp:80` for target tag `backend-service`, and confirm Apache is running (startup script re-run after Cloud NAT was created).
- **`curl 10.10.30.5` times out from `utility-vm`:** Verify `fw-allow-lb-access` allows `10.10.0.0/16` (the client subnet range, not the VIP) to target tag `backend-service`.
- **Direct SSH fails without external IP:** Use `--tunnel-through-iap` with `gcloud compute ssh` when connecting to private-only VMs.

---

## Terraform Equivalent (IaC)

For the declarative Infrastructure as Code (IaC) version of this lab, see [`terraform/internal-network-load-balancer/`](terraform/internal-network-load-balancer/README.md):

- [`versions.tf`](terraform/internal-network-load-balancer/versions.tf) — Terraform & `hashicorp/google` provider configuration
- [`variables.tf`](terraform/internal-network-load-balancer/variables.tf) — Lab variables (`project_id`, `region`, `zone_1`, `zone_2`, `zone_3`)
- [`main.tf`](terraform/internal-network-load-balancer/main.tf) — Firewall rules, Cloud Router/NAT, `utility-vm`, TCP health check, Regional Backend Service, static IP, and Internal Forwarding Rule
- [`outputs.tf`](terraform/internal-network-load-balancer/outputs.tf) — Output IPs, zone, and resource IDs
- [`terraform.tfvars.example`](terraform/internal-network-load-balancer/terraform.tfvars.example) — Sample lab variable values

---

## Optional Cleanup

If running outside a temporary Qwiklabs project and you want to tear down the created resources:

```bash
gcloud compute forwarding-rules delete my-ilb-forwarding-rule --region="$REGION" --quiet
gcloud compute addresses delete my-ilb-ip --region="$REGION" --quiet
gcloud compute backend-services delete my-ilb --region="$REGION" --quiet
gcloud compute health-checks delete my-ilb-health-check --region="$REGION" --quiet

gcloud compute instances delete utility-vm --zone="$ZONE_3" --quiet

gcloud compute routers nats delete nat-config --router="nat-router-${REGION}" --region="$REGION" --quiet
gcloud compute routers delete "nat-router-${REGION}" --region="$REGION" --quiet

gcloud compute firewall-rules delete fw-allow-lb-access fw-allow-health-checks --quiet
```
