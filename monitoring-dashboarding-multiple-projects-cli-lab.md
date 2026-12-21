# Method of Procedure (MOP): Monitoring and Dashboarding Multiple Projects

> **Lab Track:** Associate Cloud Engineer Certification — *Logging and Monitoring in Google Cloud*
> **Goal:** Centralize monitoring across three Google Cloud projects by configuring a dedicated **Scoping Project (`Monitoring Project`)**, linking two workload projects (`Worker 1` and `Worker 2`) via **Metrics Scope**, organizing resources with label-based **Monitoring Groups**, creating a **multi-project HTTP Uptime Check**, investigating failures across Metrics Explorer and Logs Explorer, and building a custom dashboard verified under **`ab` load testing**.
> **Working Directory:** [`monitoring-dashboarding-multiple-projects/`](monitoring-dashboarding-multiple-projects/README.md) (located directly under `/home/nepo/gcp-ace/`, outside `/home/nepo/gcp-ace/terraform/`).

---

## Architecture Overview

![Monitoring and Dashboarding Multiple Projects Architecture](images/monitoring-dashboarding-multiple-projects-diagram.png)

```mermaid
flowchart LR
    subgraph MON["Project 1: Monitoring Project (Scoping Project)"]
        MS["Metrics Scope<br/>Centralized View"]
        GRP["Group: Frontend Servers<br/>component == frontend"]
        SUB["Subgroup: Frontend Dev<br/>stage == dev"]
        UPC["HTTP Uptime Check<br/>Frontend Servers Uptime (1m)"]
        DASH["Dashboard: Developer's Frontend<br/>Dev Server Uptime + CPU Utilization"]
        GRP --> SUB
        MS --> GRP
        GRP --> UPC
        UPC --> DASH
    end

    subgraph W1["Project 2: Worker 1"]
        VM1["worker-1-server (e2-medium)<br/>Nginx :80<br/>Labels: component=frontend, stage=dev"]
    end

    subgraph W2["Project 3: Worker 2"]
        VM2["worker-2-server (e2-medium)<br/>Nginx :80<br/>Labels: component=frontend, stage=test"]
    end

    VM1 -. "Metrics Scope Link" .-> MS
    VM2 -. "Metrics Scope Link" .-> MS
    UPC -- "HTTP GET / :80" --> VM1
    UPC -- "HTTP GET / :80" --> VM2
    VM2 -- "Task 5: ab load test" --> VM1
```

> [!IMPORTANT]
> **Metrics Scope Best Practice:** Keep your **Scoping Project** (`Monitoring Project`) dedicated strictly to observability—do not host application workloads inside it. Attach workload projects (`Worker 1`, `Worker 2`) to that single Metrics Scope so IAM access to dashboards/alerts is cleanly decoupled from workload administration.

---

## Prerequisites & Environment Variables (Cloud Shell)

Because this lab spans **three separate GCP projects**, set your working directory under `/home/nepo/gcp-ace/monitoring-dashboarding-multiple-projects` and export environment variables for all three Project IDs before running CLI commands (or source `env.sh` inside the working directory):

```bash
cd /home/nepo/gcp-ace/monitoring-dashboarding-multiple-projects

export MONITORING_PROJECT="qwiklabs-gcp-01-d68257b4c8a6"   # Project ID 1 (Monitoring / Scoping Project)
export WORKER_1_PROJECT="qwiklabs-gcp-01-f28a9fe09466"     # Project ID 2 (Worker 1)
export WORKER_2_PROJECT="qwiklabs-gcp-01-4c3739cb6229"     # Project ID 3 (Worker 2)

export REGION="us-east1"                     # Lab-assigned Region (verify in lab)
export ZONE="us-east1-d"                     # Lab-assigned Zone (verify in lab)

gcloud auth list
gcloud config set project "$MONITORING_PROJECT"
```

---

## Task 1: Configure Worker 1 & Worker 2 (Web Servers)

In both **Worker 1** and **Worker 2**, deploy an `e2-medium` Debian 12 VM (`worker-1-server` and `worker-2-server`), allow inbound HTTP traffic (`tcp:80`), install **Nginx**, and verify both endpoints respond over HTTP.

### Option A: Cloud Console (GUI)

1. Switch to **Worker 1** (`<PROJECT_ID_2>`) using the project selector at the top of the Cloud Console.
2. Go to **Compute Engine > VM instances > Create instance**:
   - **Name:** `worker-1-server`
   - **Region / Zone:** Lab-assigned region/zone (default `e2-medium`)
   - **Boot disk:** Debian 12, 10 GB Balanced persistent disk
   - **Firewall:** Check **Allow HTTP traffic**
   - Click **Create**.
3. Click **SSH** next to `worker-1-server` and install Nginx:
   ```bash
   sudo apt-get update && sudo apt-get install -y nginx
   ```
4. Test the external IP of `worker-1-server` in your browser (`http://<WORKER_1_IP>`) — expect the **Welcome to nginx!** page.
5. Repeat Steps 1–4 in **Worker 2** (`<PROJECT_ID_3>`) naming the VM `worker-2-server`.

### Option B: `gcloud` CLI

Create the firewall rule and VM with an automated Nginx startup script in both worker projects:

```bash
# 1. Allow HTTP (tcp:80) on default VPC in both worker projects (if not already present)
for PROJ in "$WORKER_1_PROJECT" "$WORKER_2_PROJECT"; do
  gcloud compute firewall-rules create default-allow-http \
    --project="$PROJ" \
    --direction=INGRESS \
    --priority=1000 \
    --network=default \
    --action=ALLOW \
    --rules=tcp:80 \
    --source-ranges=0.0.0.0/0 \
    --target-tags=http-server || true
done

# 2. Create worker-1-server in Worker 1
gcloud compute instances create worker-1-server \
  --project="$WORKER_1_PROJECT" \
  --zone="$ZONE" \
  --machine-type=e2-medium \
  --image-family=debian-12 \
  --image-project=debian-cloud \
  --boot-disk-size=10GB \
  --boot-disk-type=pd-balanced \
  --tags=http-server \
  --metadata=startup-script='#!/bin/bash
apt-get update && apt-get install -y nginx'

# 3. Create worker-2-server in Worker 2
gcloud compute instances create worker-2-server \
  --project="$WORKER_2_PROJECT" \
  --zone="$ZONE" \
  --machine-type=e2-medium \
  --image-family=debian-12 \
  --image-project=debian-cloud \
  --boot-disk-size=10GB \
  --boot-disk-type=pd-balanced \
  --tags=http-server \
  --metadata=startup-script='#!/bin/bash
apt-get update && apt-get install -y nginx'
```

**Verify HTTP responses from Cloud Shell:**

```bash
export WORKER_1_IP=$(gcloud compute instances describe worker-1-server \
  --project="$WORKER_1_PROJECT" --zone="$ZONE" \
  --format='value(networkInterfaces[0].accessConfigs[0].natIP)')

export WORKER_2_IP=$(gcloud compute instances describe worker-2-server \
  --project="$WORKER_2_PROJECT" --zone="$ZONE" \
  --format='value(networkInterfaces[0].accessConfigs[0].natIP)')

curl -I "http://${WORKER_1_IP}"
curl -I "http://${WORKER_2_IP}"
```

---

## Task 2: Configure the Metrics Scope in Monitoring Project

Attach `Worker 1` and `Worker 2` as monitored projects inside the `Monitoring Project` Metrics Scope.

### Option A: Cloud Console (GUI)

1. Switch the Cloud Console project selector to **Monitoring Project** (`<PROJECT_ID_1>`).
2. Navigate to **Observability > Monitoring** (allow workspace/scope initialization if prompted).
3. In the left navigation pane, open **Settings > Metric scope**.
4. Click **Add GCP projects**, click **Select Projects**, check **Worker 1** and **Worker 2**, click **Select**, then click **Add projects**.
5. Inspect **Dashboards > Google Cloud > GCE > VM Instances** and **Infrastructure Summary** to confirm metrics from both `worker-1-server` and `worker-2-server` appear in one centralized view.

### Option B: Cloud Monitoring Metrics Scopes API (`curl`)

The `gcloud monitoring` CLI does not expose a native `metrics-scopes` command, so automation uses the Cloud Monitoring v1 `metricsScopes` REST endpoint:

```bash
ACCESS_TOKEN=$(gcloud auth print-access-token)

for WORKER_PROJ in "$WORKER_1_PROJECT" "$WORKER_2_PROJECT"; do
  curl -sS -X POST \
    -H "Authorization: Bearer ${ACCESS_TOKEN}" \
    -H "Content-Type: application/json" \
    -d "{\"name\": \"locations/global/metricsScopes/${MONITORING_PROJECT}/projects/${WORKER_PROJ}\"}" \
    "https://monitoring.googleapis.com/v1/locations/global/metricsScopes/${MONITORING_PROJECT}/projects"
done

# Verify attached projects
curl -sS -H "Authorization: Bearer ${ACCESS_TOKEN}" \
  "https://monitoring.googleapis.com/v1/locations/global/metricsScopes/${MONITORING_PROJECT}"
```

> [!NOTE]
> Basic Compute Engine host metrics (`cpu/utilization`, disk/network I/O) are collected automatically by the hypervisor/host without installing the Ops Agent. You only need the **Ops Agent** for guest-OS memory, disk-space utilization, process metrics, and application logs.

---

## Task 3: Label VMs & Create Monitoring Groups

Dynamic label-based **Monitoring Groups** automatically include matching resources across every project linked into the Metrics Scope.

### 1. Apply Labels to Worker VMs

#### Option A: Cloud Console (GUI)
- In **Worker 1 > Compute Engine > VM instances > `worker-1-server` > Edit > Labels**:
  - `component`: `frontend`
  - `stage`: `dev`
- In **Worker 2 > Compute Engine > VM instances > `worker-2-server` > Edit > Labels**:
  - `component`: `frontend`
  - `stage`: `test`

#### Option B: `gcloud` CLI
```bash
gcloud compute instances add-labels worker-1-server \
  --project="$WORKER_1_PROJECT" \
  --zone="$ZONE" \
  --labels=component=frontend,stage=dev

gcloud compute instances add-labels worker-2-server \
  --project="$WORKER_2_PROJECT" \
  --zone="$ZONE" \
  --labels=component=frontend,stage=test
```

### 2. Create `Frontend Servers` Group and `Frontend Dev` Subgroup

#### Option A: Cloud Console (GUI)
1. Switch back to **Monitoring Project** (`<PROJECT_ID_1>`).
2. Open **Monitoring > Groups > Create group**:
   - **Name:** `Frontend Servers`
   - **Filter Type:** `Resource Metadata`, **Field:** `user_labels`, **Key:** `component`, **Operator:** `==`, **Value:** `frontend`
   - Click **Done > Create** and verify **2 VMs** match (`worker-1-server` and `worker-2-server`).
3. Inside `Frontend Servers`, click **Create subgroup**:
   - **Name:** `Frontend Dev`
   - **Filter Type:** `Resource Metadata`, **Field:** `user_labels`, **Key:** `stage`, **Operator:** `==`, **Value:** `dev`
   - Click **Done > Create** and verify **1 VM** matches (`worker-1-server`, because subgroups implicitly AND with parent group filters).

#### Option B: Cloud Monitoring v3 REST API (`curl`)
`gcloud monitoring` does not yet provide a `groups` subcommand, so create groups via the v3 REST API:

```bash
ACCESS_TOKEN=$(gcloud auth print-access-token)

# 1. Create Parent Group: Frontend Servers
GROUP_RESP=$(curl -sS -X POST \
  -H "Authorization: Bearer ${ACCESS_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "displayName": "Frontend Servers",
    "filter": "resource.metadata.user_labels.component=\"frontend\""
  }' \
  "https://monitoring.googleapis.com/v3/projects/${MONITORING_PROJECT}/groups")

echo "$GROUP_RESP"
PARENT_GROUP_NAME=$(echo "$GROUP_RESP" | python3 -c "import sys, json; print(json.load(sys.stdin)['name'])")

# 2. Create Subgroup: Frontend Dev
curl -sS -X POST \
  -H "Authorization: Bearer ${ACCESS_TOKEN}" \
  -H "Content-Type: application/json" \
  -d "{
    \"displayName\": \"Frontend Dev\",
    \"parentName\": \"${PARENT_GROUP_NAME}\",
    \"filter\": \"resource.metadata.user_labels.stage=\\\"dev\\\"\"
  }" \
  "https://monitoring.googleapis.com/v3/projects/${MONITORING_PROJECT}/groups"
```

---

## Task 4: Create an Uptime Check & Investigate Failure

Create an HTTP Uptime Check targeting the `Frontend Servers` group so probes automatically track both `worker-1-server` and `worker-2-server`.

### 1. Create `Frontend Servers Uptime`

#### Option A: Cloud Console (GUI)
In **Monitoring Project**, open **Monitoring > Uptime checks > Create uptime check**:
- **Protocol:** `HTTP`
- **Resource Type:** `Instance`
- **Applies To:** `Group` -> `Frontend Servers`
- **Path:** `/`
- **Check Frequency:** `1 minute`
- **Alert & Notification:** Optionally enable and attach your email Notification Channel
- **Title:** `Frontend Servers Uptime`
- Note the generated **Check ID** (e.g., `frontend-servers-uptime-xxxxxx`) under the Uptime Checks list.

#### Option B: `gcloud` CLI
```bash
# List groups to grab the numeric group ID if needed
curl -sS -H "Authorization: Bearer $(gcloud auth print-access-token)" \
  "https://monitoring.googleapis.com/v3/projects/${MONITORING_PROJECT}/groups"

# Create the HTTP Uptime Check targeting the Frontend Servers group
GROUP_ID="${PARENT_GROUP_NAME##*/}"

gcloud monitoring uptime create "Frontend Servers Uptime" \
  --project="$MONITORING_PROJECT" \
  --resource-type=instance \
  --group-id="$GROUP_ID" \
  --protocol=http \
  --path="/" \
  --period=1 \
  --timeout=10
```

### 2. Simulate Failure & Inspect Metrics + Logs

Stop `worker-1-server` to trigger an outage across global uptime check probers:

```bash
gcloud compute instances stop worker-1-server \
  --project="$WORKER_1_PROJECT" \
  --zone="$ZONE"
```

Observe the failure from three places in **Monitoring Project**:

1. **Uptime Checks Dashboard:** `worker-1-server` transitions to red (`X`) while `worker-2-server` remains green.
2. **Metrics Explorer:** Query **`VM Instance > Uptime_check > Check passed`** (`monitoring.googleapis.com/uptime_check/check_passed`).
   ```bash
   # CLI check of recent uptime check configurations
   gcloud monitoring uptime list-configs --project="$MONITORING_PROJECT"
   ```
3. **Logs Explorer:** Inspect failed uptime probes directly using:
   ```text
   logName="projects/<MONITORING_PROJECT>/logs/monitoring.googleapis.com%2Fuptime_checks"
   labels.check_id="<YOUR_CHECK_ID>"
   ```
   ```bash
   gcloud logging read \
     'logName:"uptime_checks"' \
     --project="$MONITORING_PROJECT" \
     --limit=10 \
     --format="table(timestamp,labels.check_id,jsonPayload)"
   ```

> [!WARNING]
> **5-Minute Label Retention Behavior:** When a VM in a label-based Monitoring Group is **stopped**, it retains its group membership and continues receiving uptime probes for **5 minutes**. After 5 minutes without active VM uptime, Cloud Monitoring stops associating that stopped instance with the label-based group, so uptime check probes cease until the VM is started again.

---

## Task 5: Restart `worker-1-server`, Build Custom Dashboard & Run Load Test

### 1. Restart `worker-1-server`

```bash
gcloud compute instances start worker-1-server \
  --project="$WORKER_1_PROJECT" \
  --zone="$ZONE"
```

Verify both Nginx servers respond again and confirm `worker-1-server` recovers in **Uptime checks**.

### 2. Create Custom Dashboard: `Developer's Frontend`

#### Option A: Cloud Console (GUI)
In **Monitoring Project**, open **Dashboards > Create dashboard**:
1. Name the dashboard **`Developer's Frontend`**.
2. **Widget 1 — `Dev Server Uptime` (Line Chart):**
   - **Metric:** `VM Instance > Uptime_check > check_passed`
   - **Filter:** `instance_id` matching `worker-1-server`
   - **Aggregator / Aligner:** `Count true`, Minimum interval **`5m`**
3. **Widget 2 — `Dev Server CPU Utilization` (Line Chart):**
   - **Metric:** `VM Instance > Instance > CPU utilization`
   - **Filter:** `instance_name = worker-1-server`

#### Option B: `gcloud monitoring dashboards create` CLI
First retrieve `worker-1-server`'s numeric `instance_id`, then apply a JSON dashboard definition matching the exact Console filters:

```bash
export WORKER_1_ID=$(gcloud compute instances describe worker-1-server \
  --project="$WORKER_1_PROJECT" --zone="$ZONE" --format='value(id)')

cat > developers-frontend-dashboard.json <<EOF
{
  "displayName": "Developer's Frontend",
  "mosaicLayout": {
    "columns": 48,
    "tiles": [
      {
        "height": 16,
        "width": 24,
        "widget": {
          "title": "Dev Server Uptime",
          "xyChart": {
            "chartOptions": {"mode": "COLOR"},
            "dataSets": [{
              "minAlignmentPeriod": "300s",
              "plotType": "LINE",
              "timeSeriesQuery": {
                "timeSeriesFilter": {
                  "filter": "metric.type=\"monitoring.googleapis.com/uptime_check/check_passed\" resource.type=\"gce_instance\" resource.label.\"instance_id\"=\"${WORKER_1_ID}\"",
                  "aggregation": {
                    "alignmentPeriod": "300s",
                    "perSeriesAligner": "ALIGN_COUNT_TRUE"
                  }
                }
              }
            }],
            "yAxis": {"scale": "LINEAR"}
          }
        }
      },
      {
        "xPos": 24,
        "height": 16,
        "width": 24,
        "widget": {
          "title": "Dev Server CPU Utilization",
          "xyChart": {
            "chartOptions": {"mode": "COLOR"},
            "dataSets": [{
              "minAlignmentPeriod": "60s",
              "plotType": "LINE",
              "timeSeriesQuery": {
                "timeSeriesFilter": {
                  "filter": "metric.type=\"compute.googleapis.com/instance/cpu/utilization\" resource.type=\"gce_instance\" metric.label.\"instance_name\"=\"worker-1-server\"",
                  "aggregation": {
                    "alignmentPeriod": "60s",
                    "perSeriesAligner": "ALIGN_MEAN"
                  }
                }
              }
            }],
            "yAxis": {"scale": "LINEAR"}
          }
        }
      }
    ]
  }
}
EOF

gcloud monitoring dashboards create \
  --project="$MONITORING_PROJECT" \
  --config-from-file=developers-frontend-dashboard.json
```

### 3. Generate HTTP Load from `worker-2-server` Using `ab`

Refresh `WORKER_1_IP` (external ephemeral IP may change after stop/start) and run ApacheBench from `worker-2-server`:

```bash
export WORKER_1_IP=$(gcloud compute instances describe worker-1-server \
  --project="$WORKER_1_PROJECT" --zone="$ZONE" \
  --format='value(networkInterfaces[0].accessConfigs[0].natIP)')

gcloud compute ssh worker-2-server \
  --project="$WORKER_2_PROJECT" \
  --zone="$ZONE" \
  --command="sudo apt-get update && sudo apt-get install -y apache2-utils && \
    ab -s 120 -n 100000 -c 100 http://${WORKER_1_IP}/ && \
    ab -s 120 -n 500000 -c 500 http://${WORKER_1_IP}/"
```

Inspect **Dashboards > `Developer's Frontend`** in `Monitoring Project` (refresh every few minutes) to observe the CPU utilization spike on `worker-1-server`.

---

## Declarative Alternative (Terraform)

To deploy all three projects' firewall rules, worker VMs, Metrics Scope links, Monitoring Groups, Uptime Check, optional email Alert Policy, and `Developer's Frontend` custom dashboard via IaC:

- Working directory & optional IaC configuration: [monitoring-dashboarding-multiple-projects/](monitoring-dashboarding-multiple-projects/README.md)

---

## Associate Cloud Engineer (ACE) Exam Notes

1. **Scoping Project Architecture:** One **Metrics Scope** lives in one **Scoping Project** and can monitor multiple GCP projects (`Monitored Projects`). Best practice is an empty/dedicated Monitoring Project with **no application workloads**.
2. **Default Limits:** A Metrics Scope can monitor up to **375 Google Cloud projects** by default (quota-increasable), and a single monitored project can be attached to multiple Metrics Scopes if different teams need isolated views.
3. **Host vs. Guest Metrics:** Hypervisor metrics (CPU utilization, network bytes, disk IOPS) work **out of the box**. Memory utilization, swap, disk-space `%`, and Nginx/syslog forwarding require installing the **Ops Agent**.
4. **Monitoring Groups & Subgroups:** Group filters evaluate `AND` logic downward through subgroups. When labeling GCE VMs for environment separation (`component=frontend`, `stage=dev`), Uptime Checks targeting a **Group** automatically adapt as tagged instances scale up/down (with a 5-minute grace window after instance stop).

---

## Optional Cleanup

If running in a personal sandbox rather than an ephemeral Qwiklabs environment:

```bash
# Delete worker VMs & firewall rules
gcloud compute instances delete worker-1-server --project="$WORKER_1_PROJECT" --zone="$ZONE" --quiet
gcloud compute instances delete worker-2-server --project="$WORKER_2_PROJECT" --zone="$ZONE" --quiet
gcloud compute firewall-rules delete default-allow-http --project="$WORKER_1_PROJECT" --quiet
gcloud compute firewall-rules delete default-allow-http --project="$WORKER_2_PROJECT" --quiet

# Delete Uptime Check in Monitoring Project
CHECK_FULL_NAME=$(gcloud monitoring uptime list-configs --project="$MONITORING_PROJECT" --format='value(name)' | head -n1)
[ -n "$CHECK_FULL_NAME" ] && gcloud monitoring uptime delete "$CHECK_FULL_NAME" --quiet
```
