# Configure Cloud SQL (CBL037) — End-to-End CLI Guide & Architecture Notes

This document provides the complete end-to-end `gcloud` CLI Method of Procedure (MOP) and architectural study notes for **CBL037: Configure Cloud SQL**. It covers enabling the required APIs, setting up **Private Services Access (PSA)** VPC peering on `default`, creating a MySQL 8.0 Cloud SQL instance (`wordpress-db`), running **Cloud SQL Auth Proxy** on `wordpress-proxy`, and connecting two WordPress frontends over two different network paths (Proxy vs. Private IP).

---

## Lab Architecture Diagram

```mermaid
flowchart LR
    U1["User Browser"] -->|"HTTP :80"| VP["wordpress-proxy VM (Apache + PHP + WordPress)"]
    VP -->|"127.0.0.1:3306 (local)"| PXY["cloud_sql_proxy (IAM Auth + TLS Tunnel)"]
    PXY -->|"Encrypted tunnel over Public IP"| DB["wordpress-db (Cloud SQL MySQL 8.0)"]

    U2["User Browser"] -->|"HTTP :80"| VPR["wordpress-private-ip VM (default VPC, same region)"]
    VPR -->|"Direct Private IP ($SQL_PRIVATE_IP:3306)"| PSA["PSA VPC Peering (servicenetworking-googleapis-com)"]
    PSA -->|"Google Service Producer VPC (/16 -> /24 subnet)"| DB
```

**What this lab proves:** Both `wordpress-proxy` and `wordpress-private-ip` talk to the **same** `wordpress-db` backend (`wordpress` database), demonstrating the two primary ways applications connect to Cloud SQL in Google Cloud.

---

## Prerequisites & Environment Setup

Set your lab project ID, assigned region/zone, and chosen root password before executing the commands below:

```bash
export PROJECT_ID="qwiklabs-gcp-03-1ba2bf1ee00f"
export REGION="europe-west4"
export ZONE="europe-west4-b"
export ROOT_PASSWORD='Passw0rd1!'

gcloud config set project "$PROJECT_ID"
```

*(If running in Cloud Shell, `$DEVSHELL_PROJECT_ID` is already set, so you can run `export PROJECT_ID="$DEVSHELL_PROJECT_ID"`.)*

### Pre-Flight Status Checks (Recommended Before Starting)

Whenever you switch between Qwiklabs sessions or local CLI runs, verify your active account, active project, and IAM permissions first:

```bash
# 1. Check credentialed accounts and confirm the active (*) account matches your current lab
gcloud auth list

# 2. Switch active account if needed (replace with your current lab Username)
# gcloud config set account "YOUR_LAB_USERNAME@qwiklabs.net"

# 3. Verify active account and project configuration
gcloud config list

# 4. Inspect the IAM roles granted to your active account on this project
export ACTIVE_ACCOUNT=$(gcloud config get-value account)
gcloud projects get-iam-policy "$PROJECT_ID" \
  --flatten="bindings[].members" \
  --filter="bindings.members:$ACTIVE_ACCOUNT" \
  --format="table(bindings.role)"
```

---

## Task 1: Verify / Enable the Required APIs

### Why these APIs are required
- **`servicenetworking.googleapis.com` (Service Networking API):** Manages the Private Services Access (PSA) IP allocation and VPC Network Peering link between your VPC and Google's service-producer VPC. Without it, Cloud SQL cannot provision a Private IP on your VPC.
- **`sqladmin.googleapis.com` (Cloud SQL Admin API):** Required to create/manage Cloud SQL instances and databases, and used by **Cloud SQL Auth Proxy** to fetch ephemeral TLS certificates and verify IAM permissions.

### 1.1 Check if the APIs are already enabled

```bash
gcloud services list --enabled \
  --filter="config.name:(servicenetworking OR sqladmin)"
```

### 1.2 Enable only if missing

> **Note:** In some Qwiklabs environments (such as CBL037), both APIs are **pre-enabled** and your student account is intentionally granted `roles/serviceusage.serviceUsageConsumer` + `roles/cloudsql.admin` + `roles/compute.networkAdmin` rather than `serviceusage.services.enable`. If step 1.1 already shows both APIs enabled, **skip `gcloud services enable`** (running it would return `AUTH_PERMISSION_DENIED`) and proceed directly to **Task 2**.

```bash
gcloud services enable \
  servicenetworking.googleapis.com \
  sqladmin.googleapis.com
```

---

## Task 2: Create the Cloud SQL Database (`wordpress-db`)

### 2.1 Configure Private Services Access (PSA) on the `default` VPC

#### What is PSA and why does it use VPC Peering?
**Private Services Access (PSA)** is a private connection between **your VPC network** (`default`) and a **Google-managed (or third-party service producer) VPC network**. Under the hood, PSA **is built on VPC Network Peering** (`servicenetworking-googleapis-com`). Because the two VPCs exchange subnet routes over peering, you must allocate a non-overlapping internal IP range (`--purpose=VPC_PEERING`) inside your VPC so Google can assign Private IPs inside its service-producer VPC without colliding with your VM subnets.

#### Why allocate a `/16` range instead of a `/24`?
Google Cloud's minimum PSA allocation is `/24` (256 IPs), **but Google carves out an entire `/24` subnet per `(Region × Database Engine / Managed Service)`**—not per individual database instance:
- All **MySQL** instances you create in `us-central1` share **one `/24`** (e.g., 10 MySQL instances in `us-central1` use `.3` through `.12` in that same `/24`).
- Creating **PostgreSQL** instances in `us-central1` requires a **second `/24`**.
- Creating instances in a **second region** (e.g., `europe-west1`) or adding **Memorystore / Filestore / AlloyDB** requires **additional `/24` blocks**.
- Allocating a **`/16`** (`65,536` IPs = `256` separate `/24` blocks) costs **$0** and ensures you won't run out of `/24` slots as your architecture grows across regions and services.

```mermaid
flowchart TB
    ALLOC["Allocated /16 Block: e.g. 10.200.0.0/16 (256 available /24 subnets)"]
    ALLOC --> S0["10.200.0.0/24 -> MySQL instances in us-central1 (shared by all MySQL VMs here)"]
    ALLOC --> S1["10.200.1.0/24 -> PostgreSQL instances in us-central1"]
    ALLOC --> S2["10.200.2.0/24 -> MySQL read replicas in europe-west1"]
    ALLOC --> S3["10.200.3.0/24 -> Memorystore / Filestore / AlloyDB"]
```

First check if a peering range or connection already exists on `default`:

```bash
gcloud compute addresses list --global --filter="purpose=VPC_PEERING"
gcloud services vpc-peerings list --network=default
```

If none exists yet, allocate the `/16` range and establish the PSA VPC peering connection:

```bash
gcloud compute addresses create google-managed-services-default \
  --global \
  --purpose=VPC_PEERING \
  --prefix-length=16 \
  --network=default

gcloud services vpc-peerings connect \
  --service=servicenetworking.googleapis.com \
  --ranges=google-managed-services-default \
  --network=default
```

### 2.2 Create the `wordpress-db` MySQL 8.0 instance

#### Design & Sizing Reasoning
- **Edition & Machine (`--edition=enterprise --cpu=1 --memory=3840MiB`):** Dedicated-core machines (`1 vCPU, 3.75 GB`) are covered by Google Cloud's SLA (unlike shared-core `db-f1-micro` / `db-g1-small` prototypes). Each vCPU provides up to ~250 MB/s network throughput.
- **Storage (`--storage-type=SSD --storage-size=10GB`):** SSD gives low-latency performance for OLTP workloads (HDD reduces cost for infrequent access). Storage throughput scales with provisioned capacity (`GB`); in production, enable automatic storage increase (`--storage-auto-increase`) to protect SLA and prevent disk-full outages.
- **Networking (`--network=.../default --assign-ip`):** Enables **Private IP** via the PSA peering created in 2.1 while also keeping **Public IP** enabled (`--assign-ip`) so `wordpress-proxy` can connect via Cloud SQL Auth Proxy over the external interface.
- **Security (`--ssl-mode=ALLOW_UNENCRYPTED_AND_ENCRYPTED`):** Used here only because the lab's `wordpress-private-ip` PHP app connects directly over Private IP without client SSL certs. In production, enforce SSL/TLS (`ENCRYPTED_ONLY`) or use Cloud SQL Auth Proxy.

```bash
gcloud sql instances create wordpress-db \
  --database-version=MYSQL_8_0 \
  --edition=enterprise \
  --cpu=1 \
  --memory=3840MiB \
  --storage-type=SSD \
  --storage-size=10GB \
  --availability-type=zonal \
  --zone="$ZONE" \
  --network="projects/${PROJECT_ID}/global/networks/default" \
  --assign-ip \
  --ssl-mode=ALLOW_UNENCRYPTED_AND_ENCRYPTED \
  --root-password="$ROOT_PASSWORD"
```

### 2.3 Retrieve the Connection Name and Private/Public IPs

```bash
export SQL_CONNECTION=$(gcloud sql instances describe wordpress-db \
  --format="value(connectionName)")

export SQL_PRIVATE_IP=$(gcloud sql instances list \
  --flatten="ipAddresses[]" \
  --filter="name=wordpress-db AND ipAddresses.type=PRIVATE" \
  --format="value(ipAddresses.ipAddress)")

export SQL_PUBLIC_IP=$(gcloud sql instances list \
  --flatten="ipAddresses[]" \
  --filter="name=wordpress-db AND ipAddresses.type=PRIMARY" \
  --format="value(ipAddresses.ipAddress)")

echo "Connection Name : $SQL_CONNECTION"
echo "Private IP      : $SQL_PRIVATE_IP"
echo "Public IP       : $SQL_PUBLIC_IP"
```

---

## Task 3: Create the Database & Configure Cloud SQL Proxy on `wordpress-proxy`

### 3.1 Create the `wordpress` database on `wordpress-db`

```bash
gcloud sql databases create wordpress --instance=wordpress-db
gcloud sql databases list --instance=wordpress-db
```

### 3.2 Inspect the pre-provisioned VMs (`wordpress-proxy` and `wordpress-private-ip`)

Both VMs are preconfigured with Apache/PHP/WordPress, HTTP port `80` firewall tags, and a least-privilege service account scoped for Cloud SQL access:

```bash
gcloud compute instances list \
  --format="table(name,zone,tags.items,serviceAccounts[].email,networkInterfaces[0].networkIP,networkInterfaces[0].accessConfigs[0].natIP)"

export PROXY_ZONE=$(gcloud compute instances list \
  --filter="name=wordpress-proxy" --format="value(zone.basename())")

export PRIVATE_VM_ZONE=$(gcloud compute instances list \
  --filter="name=wordpress-private-ip" --format="value(zone.basename())")

export PROXY_EXTERNAL_IP=$(gcloud compute instances describe wordpress-proxy \
  --zone="$PROXY_ZONE" --format="value(networkInterfaces[0].accessConfigs[0].natIP)")

export PRIVATE_VM_EXTERNAL_IP=$(gcloud compute instances describe wordpress-private-ip \
  --zone="$PRIVATE_VM_ZONE" --format="value(networkInterfaces[0].accessConfigs[0].natIP)")

echo "wordpress-proxy      ($PROXY_ZONE)      -> http://$PROXY_EXTERNAL_IP"
echo "wordpress-private-ip ($PRIVATE_VM_ZONE) -> http://$PRIVATE_VM_EXTERNAL_IP"
```

### 3.3 Download and start Cloud SQL Auth Proxy on `wordpress-proxy`

#### Why use Cloud SQL Auth Proxy?
When an application cannot (or does not) reach Cloud SQL over Private IP—for example, from another region, another VPC, another project, or on-premises—**Cloud SQL Auth Proxy** provides:
1. **Automatic TLS encryption** without manually managing or rotating server/client SSL certificates.
2. **IAM-based authentication** using the VM's service account (`roles/cloudsql.client` + SQL scope), so you don't have to open Cloud SQL's Authorized Networks to `0.0.0.0/0` or track ephemeral VM IPs.

Connect to `wordpress-proxy` via SSH:

```bash
gcloud compute ssh wordpress-proxy --zone="$PROXY_ZONE"
```

Inside the `wordpress-proxy` SSH session, download `cloud-sql-proxy` v2.26.3, set `SQL_CONNECTION`, and start the proxy listening locally on `127.0.0.1:3306`:

```bash
wget https://storage.googleapis.com/cloud-sql-connectors/cloud-sql-proxy/v2.26.3/cloud-sql-proxy.linux.amd64 \
  -O cloud_sql_proxy && chmod +x cloud_sql_proxy

export SQL_CONNECTION="<YOUR_SQL_CONNECTION_NAME>"
echo "$SQL_CONNECTION"

./cloud_sql_proxy --port 3306 "$SQL_CONNECTION" &
```

Wait until you see:
`Listening on 127.0.0.1:3306` / `The proxy has started successfully and is ready for new connections!`, then press **Enter**.

> **Tip:** Keep this SSH session open while completing Task 4 (or launch with `nohup ./cloud_sql_proxy --port 3306 "$SQL_CONNECTION" > proxy.log 2>&1 &` so the background proxy survives if the SSH session closes).

*(Inside `wordpress-proxy`, you can also verify its external IP via the Compute Engine metadata server:)*

```bash
curl -H "Metadata-Flavor: Google" \
  http://169.254.169.254/computeMetadata/v1/instance/network-interfaces/0/access-configs/0/external-ip && echo
```

---

## Task 4: Connect WordPress on `wordpress-proxy` via Cloud SQL Proxy

1. Open `http://<PROXY_EXTERNAL_IP>` in your browser (use `http://`, not `https://`; if warned about an insecure connection, click **Continue to site**).
2. Click **Let's go!** and enter:
   - **Database Name:** `wordpress`
   - **Username:** `root`
   - **Password:** `<ROOT_PASSWORD>`
   - **Database Host:** `127.0.0.1`
   *(Why `127.0.0.1`? WordPress sends unencrypted local MySQL traffic to loopback `127.0.0.1:3306`, where `cloud_sql_proxy` intercepts it and forwards it over an authenticated TLS tunnel to `wordpress-db`.)*
3. Click **Submit** → **Run the installation**.
4. Fill in a demo site title, username, password, and email, then click **Install WordPress**.
5. Once **Success!** appears, strip the path after `http://<PROXY_EXTERNAL_IP>` and reload to verify the live WordPress blog.

---

## Task 5: Connect WordPress on `wordpress-private-ip` via Private IP

### Why use Private IP here?
Because `wordpress-private-ip` is in the **same VPC (`default`) and same region (`$REGION`)** as `wordpress-db`, connecting directly to `$SQL_PRIVATE_IP` keeps all traffic on Google's internal network—reducing latency, eliminating internet egress, removing the need to run a proxy sidecar/process, and shrinking the database's public attack surface (in production, you would disable Public IP completely with `--no-assign-ip`).

1. Print the URL and Private IP from your Cloud Shell / local terminal:
   ```bash
   echo "Open in browser : http://$PRIVATE_VM_EXTERNAL_IP"
   echo "Database Host   : $SQL_PRIVATE_IP"
   ```
2. Open `http://<PRIVATE_VM_EXTERNAL_IP>` in your browser and click **Let's go!**.
3. Enter:
   - **Database Name:** `wordpress`
   - **Username:** `root`
   - **Password:** `<ROOT_PASSWORD>`
   - **Database Host:** `<SQL_PRIVATE_IP>` *(the Private IP of `wordpress-db`)*
4. Click **Submit** → **Run the installation**.
5. WordPress reports **"Already Installed!"**—confirming that `wordpress-private-ip` connected over Private IP to the exact same `wordpress-db` tables initialized by `wordpress-proxy` in Task 4.
6. Remove the path after `http://<PRIVATE_VM_EXTERNAL_IP>` and press **Enter** to view the WordPress blog.

---

## Task 6: Architecture & ACE Exam Study Notes

### 6.1 Connection Methods Compared

| Connection Method | Source VM | Database Host Used | Requirements | When to Use |
| :--- | :--- | :--- | :--- | :--- |
| **Cloud SQL Auth Proxy** | `wordpress-proxy` | `127.0.0.1` (tunnels to `$SQL_CONNECTION`) | Public IP (or Private IP) + `sqladmin` API + IAM (`Cloud SQL Client`) | Client is in another region, another VPC, another project, or on-premises |
| **Private IP (PSA)** | `wordpress-private-ip` | `$SQL_PRIVATE_IP` | `servicenetworking` API + PSA VPC peering + same VPC network | Client and Cloud SQL are in the same VPC & region (best latency & security) |

### 6.2 Cloud SQL (Managed PaaS) vs. SQL on Compute Engine (Self-Managed IaaS)

| Area | Cloud SQL | Self-Managed SQL on Compute Engine VM |
| :--- | :--- | :--- |
| **OS & DB Patching** | Managed automatically by Google | You manually patch the OS and DB software |
| **Backups & PITR** | Built-in automated backups + Point-in-Time Recovery | You build and test dumps, snapshots, and log shipping |
| **High Availability** | Push-button regional HA (`--availability-type=regional`) with automatic failover | You manually configure and maintain clustering (e.g., Patroni, Group Replication) |
| **OS / Root Access** | No SSH/OS access; curated DB flags and extensions | Full root OS access, custom kernel tuning, any DB engine (e.g., Oracle, MariaDB) |
| **When to Choose** | Default choice for MySQL, PostgreSQL, or SQL Server | Only when you need unsupported engines, OS access, or custom DB extensions |

### 6.3 Private Services Access (PSA) vs. Private Service Connect (PSC)

In Task 2, the Console offered **Private Services Access (PSA)** and **Private Service Connect (PSC)**:

| Feature | Private Services Access (PSA) | Private Service Connect (PSC) |
| :--- | :--- | :--- |
| **Underlying Tech** | **VPC Network Peering** (`servicenetworking`) | **Service endpoints / forwarding rules** (no VPC peering) |
| **IP Space Needed** | Requires a dedicated `/24`–`/16` CIDR allocation (`--purpose=VPC_PEERING`) | Uses only **1 IP** from an existing subnet per endpoint |
| **Overlapping IPs** | **Not allowed** (peered VPCs must have unique CIDRs) | **Allowed** (no VPC route exchange) |
| **Multi-VPC / Hybrid** | Non-transitive; limited by VPC Peering quotas | Works cleanly across multiple VPCs, projects, and hybrid VPN/Interconnect |
| **Other Use Cases** | Also powers Memorystore, Filestore, AlloyDB, Vertex AI, Cloud Build pools | Modern Google-recommended approach for new enterprise/multi-VPC designs |

### 6.4 What Happens Across a Different Region vs. a Different VPC?

| Where is `wordpress-db` relative to the VM? | Direct Private IP Works? | Why? |
| :--- | :--- | :--- |
| **Same VPC, Same Region** | **Yes** *(Recommended)* | Direct PSA peering route (`peering-route-*`), lowest latency, no cross-region egress |
| **Same VPC, Different Region** | **Yes** *(Not optimal)* | VPCs & PSA peering are **global** across regions, but adds inter-region latency & cross-region egress costs |
| **Different VPC** *(even if peered to `default`)* | **No** *(Times out)* | VPCs are isolated and **VPC Peering is non-transitive** (`default` cannot hop through `vpc-b` to reach `servicenetworking`) |

- **Why `wordpress-proxy` could also reach `$SQL_PRIVATE_IP` in this lab:** Both `wordpress-proxy` and `wordpress-private-ip` were provisioned inside the same `default` VPC (`europe-west4`), so both inherited the `10.114.0.0/24 -> servicenetworking-googleapis-com` peering route. In production, if your app lives in a **different VPC** or on-premises, Private IP fails and you use **`cloud_sql_proxy`**, **Private Service Connect (PSC)**, or **Shared VPC**.

### 6.5 Verifying Connectivity & Inspecting PSA Peering Routes

- **Why `ping` fails on Cloud SQL IPs:** Cloud SQL intentionally drops all ICMP packets on both Private IP and Public IP (`100% packet loss` is normal). Test **TCP port `3306`** instead:

```bash
# Built-in bash TCP handshake check (no nc/telnet needed)
timeout 3 bash -c "</dev/tcp/${SQL_PRIVATE_IP}/3306" && echo "TCP 3306 reachable!" || echo "Blocked"

# Direct MySQL login check (if mysql/mariadb client is installed)
mysql -h "$SQL_PRIVATE_IP" -u root -p"$ROOT_PASSWORD" -e "SHOW DATABASES;"
```

- **Inspect the active PSA VPC peering and exported route:**

```bash
gcloud compute networks peerings list --network=default
gcloud services vpc-peerings list --network=default
gcloud compute routes list --filter="network:default"
```

---

## Optional Cleanup

If running outside a temporary lab and you want to tear down the Cloud SQL and PSA resources:

```bash
# Delete the Cloud SQL instance
gcloud sql instances delete wordpress-db --quiet

# Delete PSA VPC peering and allocated range (only if no other Cloud SQL instances use it)
gcloud services vpc-peerings delete \
  --service=servicenetworking.googleapis.com \
  --network=default --quiet

gcloud compute addresses delete google-managed-services-default --global --quiet
```
