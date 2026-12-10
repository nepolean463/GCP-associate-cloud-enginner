# Monitor Resources with Google Cloud Observability (CBL012) — GUI & CLI Guide

This document provides the complete end-to-end **Google Cloud Console (GUI)** and **`gcloud` CLI** Method of Procedure (MOP) and SRE/observability study notes for **CBL012: Monitor Resources with Google Cloud Observability**—covering verifying the pre-provisioned `nginxstack` VMs, creating a custom Cloud Monitoring dashboard (`My Dashboard`) with a CPU utilization chart (`My Chart`), building a multi-condition alerting policy (`My Alert Policy`) with an email notification channel, creating a dynamic resource group (`VM instances`), configuring an HTTP uptime check (`My Uptime check`), and disabling the alerting policy cleanly.

---

## Lab Architecture Diagram

```mermaid
flowchart LR
    VMS["GCE VMs: nginxstack-1, nginxstack-2, nginxstack-3"] -->|System metrics| MON["Cloud Monitoring Workspace"]
    MON -->|Line widget CPU utilization| DASH["Custom Dashboard: My Dashboard"]
    MON -->|Name contains nginx| GRP["Resource Group: VM instances"]
    GRP -->|HTTP check every 1 min| UPT["Uptime Check: My Uptime check"]
    MON -->|All conditions met| POL["Alert Policy: My Alert Policy"]
    POL -->|Sends notification| CH["Notification Channel (Email)"]
    UPT -->|Alerts via| CH
```

---

## Prerequisites & Environment Setup

Set your lab project ID and personal notification email address before running the commands below:

```bash
export PROJECT_ID="qwiklabs-gcp-04-721f3b5b954d"
export NOTIFY_EMAIL="your-email@example.com"

gcloud config set project "$PROJECT_ID"
```

*(If running in Cloud Shell, `$DEVSHELL_PROJECT_ID` is already set, so you can run `export PROJECT_ID="$DEVSHELL_PROJECT_ID"`.)*

### Pre-Flight Status Checks

```bash
gcloud auth list
gcloud config list
gcloud services list --enabled --filter="config.name:(compute OR monitoring)"
```

*(If `monitoring.googleapis.com` is not enabled yet, run `gcloud services enable monitoring.googleapis.com`.)*

---

## Task 1: Verify Pre-Provisioned Resources

### GUI (Cloud Console)
1. Open **Navigation menu → Compute Engine → VM instances**.
2. Verify that `nginxstack-1`, `nginxstack-2`, and `nginxstack-3` are visible and running.

### CLI (`gcloud`)
List the Compute Engine VM instances and confirm `nginxstack-1`, `nginxstack-2`, and `nginxstack-3` are `RUNNING`:

```bash
gcloud compute instances list
```

---

## Task 2: Create a Custom Dashboard (`My Dashboard`)

### Why Monitoring Matters (SRE Context)
> **Check Question:** *Why is monitoring important to Google?*
> **Answer:** **It is at the base of site reliability which incorporates aspects of software engineering and applies that to operations whose goals are to create ultra-scalable and highly reliable software systems.**

### 2.1 Create `My Dashboard` and Add `My Chart` (`CPU utilization`)

#### GUI (Cloud Console)
1. Open **Navigation menu → Monitoring** (wait for the Monitoring workspace to initialize).
2. In the Monitoring left pane, click **Dashboards → Create Custom Dashboard → New Dashboard**.
3. Rename the dashboard to **`My Dashboard`** and click outside the text box.
4. Click **Add widget → Line**.
5. Set **Widget title** to **`My Chart`**.
6. Under **Select a metric**, type `CPU utilization` (uncheck **Active** if needed) → **VM Instance → Instance → CPU utilization → Apply**.
7. Click **+ Add Filter** to explore filtering options, then click **Apply** to save the chart.
8. *(Optional)* Open **Monitoring → Metrics explorer**, click **Select a metric**, and recreate the chart ad-hoc without saving a dashboard.

#### CLI (`gcloud`)
`gcloud monitoring dashboards create` accepts a JSON or YAML dashboard definition:

```bash
cat << 'EOF' > dashboard.json
{
  "displayName": "My Dashboard",
  "gridLayout": {
    "columns": "2",
    "widgets": [
      {
        "title": "My Chart",
        "xyChart": {
          "dataSets": [
            {
              "timeSeriesQuery": {
                "timeSeriesFilter": {
                  "filter": "metric.type=\"compute.googleapis.com/instance/cpu/utilization\" resource.type=\"gce_instance\"",
                  "aggregation": {
                    "alignmentPeriod": "60s",
                    "perSeriesAligner": "ALIGN_MEAN"
                  }
                }
              },
              "plotType": "LINE"
            }
          ]
        }
      }
    ]
  }
}
EOF

gcloud monitoring dashboards create --config-from-file=dashboard.json
```

Verify the dashboard was created:

```bash
gcloud monitoring dashboards list --format="table(name,displayName)"
```

### 2.2 Metrics Explorer (Ad-hoc Querying)
- **Dashboards** save permanent charts for ongoing team visibility.
- **Metrics Explorer** (in the Cloud Console under **Monitoring → Metrics explorer**) lets you explore raw metrics, filters, and aggregations interactively without saving a dashboard.

---

## Task 3: Create a Multi-Condition Alerting Policy (`My Alert Policy`)

### Reducing Alert Fatigue (SRE Principle)
> **Check Question:** *Which strategy effectively reduces alert fatigue?*
> **Answer:** **Configure alerting on symptoms and not necessarily causes.**
> *(Alerting on user-facing symptoms like high latency or 5xx error rates avoids waking engineers for noisy underlying cause spikes that don't actually impact users.)*

### 3.1 Create an Email Notification Channel

#### GUI (Cloud Console)
1. In Monitoring, click **Alerting → + Create policy** (keep this tab open while adding the channel, or open **Alerting → Edit notification channels**).
2. In **Configure notifications and finalize alert**, click **Notification Channels → Manage Notification Channels** (opens a new tab).
3. Next to **Email**, click **Add New**, enter your personal email address and a **Display name**, and click **Save**.

#### CLI (`gcloud`)

```bash
gcloud beta monitoring channels create \
  --display-name="My Lab Email" \
  --type=email \
  --channel-labels=email_address="$NOTIFY_EMAIL"
```

Save the created notification channel resource name:

```bash
export CHANNEL_ID=$(gcloud beta monitoring channels list \
  --filter='displayName="My Lab Email"' \
  --format="value(name)")

echo "Notification Channel: $CHANNEL_ID"
```

### 3.2 Create the Multi-Condition Alerting Policy (`All conditions are met` → `combiner: AND`)

#### GUI (Cloud Console)
1. In **Monitoring → Alerting**, click **+ Create policy**.
2. **Condition 1 (`CPU usage`):**
   - Click **Select a metric**, uncheck **Active**, type `VM Instance`, select **VM Instance → Instance → CPU usage → Apply**.
   - Set **Rolling windows** to `1 min`, click **Next**.
   - Set **Threshold position** to `Above Threshold`, **Threshold value** to `20`, click **Next**.
3. **Condition 2 (`CPU utilization`):**
   - Click **+ Add alert condition**.
   - Click **Select a metric**, uncheck **Active**, select **VM Instance → Instance → CPU utilization → Apply**.
   - Set **Rolling windows** to `1 min`, click **Next**.
   - Set **Threshold position** to `Above Threshold`, **Threshold value** to `20`, click **Next**.
4. Set **Multi-condition trigger** to **All conditions are met**, click **Next**.
5. Under **Notification Channels**, click **Refresh**, select your Email channel display name, and click **Ok**.
6. Set **Alert policy name** to **`My Alert Policy`**, click **Next**, review, and click **Create Policy**.

#### CLI (`gcloud`)

> **Important API vs. UI Unit Difference:**
> In the Cloud Console UI, `CPU utilization` lets you enter `20` (for `20%`), whereas in the Cloud Monitoring JSON API, `compute.googleapis.com/instance/cpu/utilization` is a fraction (`0.0` to `1.0`), so `20%` is `0.20`. Similarly, `compute.googleapis.com/instance/cpu/usage_time` is aligned with `ALIGN_RATE` (`20` vCPU-seconds/sec or `0.20` depending on metric alignment). Setting `"combiner": "AND"` implements *"All conditions are met"*.

```bash
cat << EOF > alert-policy.json
{
  "displayName": "My Alert Policy",
  "combiner": "AND",
  "conditions": [
    {
      "displayName": "VM Instance - CPU usage",
      "conditionThreshold": {
        "filter": "resource.type = \"gce_instance\" AND metric.type = \"compute.googleapis.com/instance/cpu/usage_time\"",
        "comparison": "COMPARISON_GT",
        "thresholdValue": 20,
        "duration": "60s",
        "aggregations": [
          {
            "alignmentPeriod": "60s",
            "perSeriesAligner": "ALIGN_RATE"
          }
        ],
        "trigger": {
          "count": 1
        }
      }
    },
    {
      "displayName": "VM Instance - CPU utilization",
      "conditionThreshold": {
        "filter": "resource.type = \"gce_instance\" AND metric.type = \"compute.googleapis.com/instance/cpu/utilization\"",
        "comparison": "COMPARISON_GT",
        "thresholdValue": 0.20,
        "duration": "60s",
        "aggregations": [
          {
            "alignmentPeriod": "60s",
            "perSeriesAligner": "ALIGN_MEAN"
          }
        ],
        "trigger": {
          "count": 1
        }
      }
    }
  ],
  "notificationChannels": [
    "${CHANNEL_ID}"
  ],
  "enabled": true
}
EOF

gcloud monitoring policies create --policy-from-file=alert-policy.json
```

Verify the alerting policy and save its resource ID:

```bash
gcloud monitoring policies list --format="table(name,displayName,enabled,combiner)"

export POLICY_ID=$(gcloud monitoring policies list \
  --filter='displayName="My Alert Policy"' \
  --format="value(name)")

echo "Alert Policy ID: $POLICY_ID"
```

---

## Task 4: Create a Dynamic Resource Group (`VM instances`)

### Why Resource Groups?
Instead of hardcoding individual VM names (`nginxstack-1`, `nginxstack-2`, `nginxstack-3`), a **Resource Group** dynamically tracks any resource matching a filter (such as name containing `nginx`). When autoscaling adds `nginxstack-4`, it is automatically included in the group's dashboard and uptime checks.

### GUI (Cloud Console)
1. In the Monitoring left pane, click **Groups → + Create Group**.
2. Set **Name** to **`VM instances`**.
3. Under **Criteria**, set **Value** to **`nginx`**, click **Done**, then click **Create**.
4. Review the group dashboard Cloud Monitoring automatically created.

### CLI (Monitoring v3 REST API)
Because `gcloud monitoring` does not expose a `groups` subcommand, create the group via the Cloud Monitoring v3 REST API:

```bash
export ACCESS_TOKEN=$(gcloud auth print-access-token)

curl -s -X POST \
  -H "Authorization: Bearer $ACCESS_TOKEN" \
  -H "Content-Type: application/json" \
  "https://monitoring.googleapis.com/v3/projects/${PROJECT_ID}/groups" \
  -d '{
    "displayName": "VM instances",
    "filter": "resource.type = \"gce_instance\" AND metadata.system_labels.name = has_substring(\"nginx\")"
  }' | python3 -m json.tool
```

Retrieve the new group ID (`GROUP_ID`) for Task 5:

```bash
export GROUP_ID=$(curl -s \
  -H "Authorization: Bearer $(gcloud auth print-access-token)" \
  "https://monitoring.googleapis.com/v3/projects/${PROJECT_ID}/groups" \
  | python3 -c "import json,sys; gs=json.load(sys.stdin).get('group',[]); print(next((g['name'].split('/')[-1] for g in gs if g.get('displayName')=='VM instances'), ''))")

echo "Group ID: $GROUP_ID"
```

---

## Task 5: Create an Uptime Check (`My Uptime check`)

### Valid Notification Targets
> **Check Question:** *Select all valid targets for Cloud Monitoring uptime alert notifications.*
> **Answers:** **`email`**, **`SMS`**, **`webhook`**, **`3rd party service`** (e.g., Slack, PagerDuty), and **`Pub/sub`** *(NOT `EC2 service`)*.

### 5.1 Create the HTTP uptime check targeting the `VM instances` group

#### GUI (Cloud Console)
1. In the Monitoring left pane, click **Uptime checks → + Create uptime check**.
2. Set:
   - **Protocol:** `HTTP`
   - **Resource Type:** `Instance`
   - **Applies To:** `Group`
   - **Group:** `VM instances`
   - **Check Frequency:** `1 minute`
3. Click **Continue** (keep response validation defaults).
4. Under **Alert & Notification**, select your Email notification channel, then click **Continue**.
5. Set **Title** to **`My Uptime check`**.
6. Click **Test** to verify connectivity (green checkmark), then click **Create**.

#### CLI (`gcloud`)

```bash
gcloud monitoring uptime create "My Uptime check" \
  --group-id="$GROUP_ID" \
  --group-type=gce-instance \
  --protocol=http \
  --period=1
```

Verify the uptime check:

```bash
gcloud monitoring uptime list-configs --format="table(name,displayName,period)"
```

*(Note: When you toggle **Alert & Notification** in the Cloud Console during Uptime Check creation, Console also automatically creates an uptime alerting policy attached to your chosen notification channel.)*

---

## Task 6: Disable the Alerting Policy

### Why disable alerting policies before ending a lab?
Alerting policies can remain active briefly while a temporary project is being torn down. Disabling the policy ensures no stray alerts fire during project cleanup.

### GUI (Cloud Console)
1. In Monitoring, click **Alerting → See all policies**.
2. Click the **Enabled** toggle beside **`My Alert Policy`** and click **Turn off** in the confirmation dialog.

### CLI (`gcloud`)

```bash
gcloud monitoring policies update "$POLICY_ID" --no-enabled
```

Verify `enabled: False`:

```bash
gcloud monitoring policies list --format="table(name,displayName,enabled)"
```

---

## Task 7: Review & ACE Exam Study Notes

| Cloud Monitoring Feature | Purpose | CLI / API Mechanism |
| :--- | :--- | :--- |
| **Custom Dashboards** | Persistent charts & KPIs for ops teams | `gcloud monitoring dashboards create --config-from-file` |
| **Alerting Policies** | Trigger notifications on single or combined (`AND`/`OR`) metric thresholds | `gcloud monitoring policies create --policy-from-file` |
| **Notification Channels** | Delivery targets (Email, SMS, Slack, PagerDuty, Webhook, Pub/Sub) | `gcloud beta monitoring channels create` |
| **Resource Groups** | Dynamic collections of VMs/resources via name/label filters | Monitoring v3 REST API (`/v3/projects/.../groups`) |
| **Uptime Checks** | Periodic external HTTP/HTTPS/TCP probes against URLs, VMs, or Groups | `gcloud monitoring uptime create` |

---

## Optional Cleanup

If running outside a temporary lab and you want to remove the Monitoring configs and local JSON files:

```bash
# Delete uptime check, alerting policy, dashboard, and notification channel
export UPTIME_ID=$(gcloud monitoring uptime list-configs --filter='displayName="My Uptime check"' --format="value(name)")
gcloud monitoring uptime delete "$UPTIME_ID" --quiet
gcloud monitoring policies delete "$POLICY_ID" --quiet
export DASH_ID=$(gcloud monitoring dashboards list --filter='displayName="My Dashboard"' --format="value(name)")
gcloud monitoring dashboards delete "$DASH_ID" --quiet
gcloud beta monitoring channels delete "$CHANNEL_ID" --quiet

# Delete resource group via API
curl -s -X DELETE \
  -H "Authorization: Bearer $(gcloud auth print-access-token)" \
  "https://monitoring.googleapis.com/v3/projects/${PROJECT_ID}/groups/${GROUP_ID}"

rm -f dashboard.json alert-policy.json
```
