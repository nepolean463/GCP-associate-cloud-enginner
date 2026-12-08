# Examine Billing Data with BigQuery (CBL009) — End-to-End CLI Guide & Notes

This document provides the complete end-to-end `bq` / `gcloud` CLI Method of Procedure (MOP) and architectural notes for **CBL009: Examine Billing data with BigQuery**—covering creating a BigQuery dataset with a 1-day default table expiration, loading an Avro billing export from Cloud Storage into a native BigQuery table, inspecting schema/row metadata, and running Standard SQL analytics queries.

---

## Lab Workflow Diagram

```mermaid
flowchart LR
    GCS["Cloud Storage Bucket (BillingExport-2020-09-18.avro)"] -->|bq load AVRO job| BQ["BigQuery Native Table (billing_dataset.sampleinfotable)"]
    BQ -->|bq show and bq head| META["Schema, Row Count, and Preview"]
    BQ -->|bq query Standard SQL| SQL["Billing Cost and Usage Insights"]
```

---

## Prerequisites & Environment Setup

Set your lab project ID and dataset/table identifiers before running the commands below:

```bash
export PROJECT_ID="qwiklabs-gcp-01-dbba037e0c05"
export DATASET_ID="billing_dataset"
export TABLE_ID="sampleinfotable"
export LOCATION="US"

gcloud config set project "$PROJECT_ID"
```

*(If running in Cloud Shell, `$DEVSHELL_PROJECT_ID` is already set, so you can run `export PROJECT_ID="$DEVSHELL_PROJECT_ID"`.)*

### Pre-Flight Status Checks

```bash
gcloud auth list
gcloud config list
gcloud services list --enabled --filter="config.name:bigquery"
```

*(If `bigquery.googleapis.com` is not enabled, run `gcloud services enable bigquery.googleapis.com`.)*

---

## Task 1: Create the Dataset and Import Billing Data

### 1.1 Create `billing_dataset` in `US` with a 1-day (`86400s`) default table expiration

#### Why these settings?
- **Data location (`US`):** BigQuery datasets are bound to a specific region or multi-region (`US`, `EU`, etc.) at creation time and cannot be moved afterward. Because the lab's source Avro bucket (`gs://cloud-training/...`) is in `US`, placing the dataset in `US` keeps the load job in the same multi-region.
- **Default table expiration (`86400` seconds = 1 day):** Automatically deletes newly created tables in this dataset after 24 hours—a common best practice for temporary/staging datasets to avoid forgotten storage costs.

```bash
bq --location="$LOCATION" mk \
  --dataset \
  --default_table_expiration=86400 \
  --description="Billing export lab dataset" \
  "${PROJECT_ID}:${DATASET_ID}"
```

Verify the dataset exists and check its location/expiration:

```bash
bq ls --project_id="$PROJECT_ID"
bq show --format=prettyjson "${PROJECT_ID}:${DATASET_ID}"
```

### 1.2 Load the Avro billing export from Cloud Storage into `sampleinfotable`

#### Why Avro and Native Table?
- **Avro format:** Avro is a self-describing binary format—its file header embeds the full schema (including nested `RECORD` / `STRUCT` fields like `service.description`, `sku.description`, `project.id`, and `usage.amount`). BigQuery automatically creates the table schema without needing a separate schema JSON file.
- **Native table:** Importing into a BigQuery **native table** stores the data in BigQuery's **Capacitor** columnar format, giving much faster SQL performance and accurate row/byte metadata compared to querying an external GCS table directly.

```bash
bq --location="$LOCATION" load \
  --source_format=AVRO \
  "${PROJECT_ID}:${DATASET_ID}.${TABLE_ID}" \
  "gs://cloud-training/archinfra/BillingExport-2020-09-18.avro"
```

---

## Task 2: Examine the Table Schema, Details, and Preview

### 2.1 View schema, row count, and table metadata

```bash
# Compact schema and table summary
bq show "${PROJECT_ID}:${DATASET_ID}.${TABLE_ID}"

# Detailed JSON including numRows, numBytes, and expirationTime
bq show --format=prettyjson "${PROJECT_ID}:${DATASET_ID}.${TABLE_ID}"
```

To print just the total row count (`numRows`):

```bash
bq show --format=json "${PROJECT_ID}:${DATASET_ID}.${TABLE_ID}" \
  | python3 -c "import json,sys; print('Total rows:', json.load(sys.stdin)['numRows'])"
```

> **Check Question:** *What is the total number of rows in the table?*
> **Answer:** **`415,602`** (as confirmed in `numRows` and Task 4).

### 2.2 Preview rows (equivalent to the Console **Preview** tab)

`bq head` reads table rows directly from storage metadata **without running a billed query job**:

```bash
bq head -n 5 "${PROJECT_ID}:${DATASET_ID}.${TABLE_ID}"
```

---

## Task 3: Compose a Simple Query

> **Note on `bq query` dialect:** Always pass `--use_legacy_sql=false` in the `bq` CLI to ensure **GoogleSQL (Standard SQL)** is used (which supports backticks `` `dataset.table` `` and nested struct dot-notation like `service.description`).

Run the filter query (`cost > 0`):

```bash
bq query --use_legacy_sql=false \
  'SELECT * FROM `billing_dataset.sampleinfotable` WHERE cost > 0'
```

To count the exact number of rows where `cost > 0` directly:

```bash
bq query --use_legacy_sql=false \
  'SELECT COUNT(*) AS positive_cost_rows FROM `billing_dataset.sampleinfotable` WHERE cost > 0'
```

*(Note: By default `bq query` prints at most 100 rows unless `--max_rows` is increased; using `COUNT(*)` gives the exact total regardless of display limits.)*

---

## Task 4: Analyze the Billing Dataset with Standard SQL

All queries below use Standard SQL (`--use_legacy_sql=false`). Because `sampleinfotable` stores nested `STRUCT` fields (`project`, `service`, `sku`, `location`, `usage`), you access subfields using dot notation (e.g., `service.description`, `usage.unit`).

### 4.1 Select specific billing columns (columnar best practice)

```bash
bq query --use_legacy_sql=false \
  'SELECT billing_account_id, project.id, project.name, service.description,
          currency, currency_conversion_rate, cost, usage.amount, usage.pricing_unit
   FROM `billing_dataset.sampleinfotable`'
```

### 4.2 Latest 100 records with positive charges (`cost > 0`)

```bash
bq query --use_legacy_sql=false --max_rows=100 \
  'SELECT service.description, sku.description, location.country, cost,
          project.id, project.name, currency, currency_conversion_rate,
          usage.amount, usage.unit
   FROM `billing_dataset.sampleinfotable`
   WHERE cost > 0
   ORDER BY usage_end_time DESC
   LIMIT 100'
```

### 4.3 All charges greater than `$10`

```bash
bq query --use_legacy_sql=false \
  'SELECT service.description, sku.description, location.country, cost,
          project.id, project.name, currency, currency_conversion_rate,
          usage.amount, usage.unit
   FROM `billing_dataset.sampleinfotable`
   WHERE cost > 10'
```

### 4.4 Product with the most billing records

```bash
bq query --use_legacy_sql=false \
  'SELECT service.description, COUNT(*) AS billing_records
   FROM `billing_dataset.sampleinfotable`
   GROUP BY service.description
   ORDER BY billing_records DESC'
```

### 4.5 Most frequently charged product with `cost > 1`

```bash
bq query --use_legacy_sql=false \
  'SELECT service.description, COUNT(*) AS billing_records
   FROM `billing_dataset.sampleinfotable`
   WHERE cost > 1
   GROUP BY service.description
   ORDER BY billing_records DESC'
```

### 4.6 Most commonly charged unit of measure (`cost > 0`)

```bash
bq query --use_legacy_sql=false \
  'SELECT usage.unit, COUNT(*) AS billing_records
   FROM `billing_dataset.sampleinfotable`
   WHERE cost > 0
   GROUP BY usage.unit
   ORDER BY billing_records DESC'
```

### 4.7 Product with the highest aggregate cost

```bash
bq query --use_legacy_sql=false \
  'SELECT service.description, ROUND(SUM(cost), 2) AS total_cost
   FROM `billing_dataset.sampleinfotable`
   GROUP BY service.description
   ORDER BY total_cost DESC'
```

---

## Task 5: Architecture & ACE Exam Study Notes

### 5.1 BigQuery Cost & Performance Best Practices
- **Avoid `SELECT *` in production:** BigQuery uses **columnar storage (Capacitor)** and bills on-demand queries by the **bytes scanned from the columns you select**. Selecting only `service.description` and `cost` scans far less data—and costs much less—than `SELECT *`.
- **Estimate cost before running (`--dry_run`):**
  ```bash
  bq query --use_legacy_sql=false --dry_run \
    'SELECT service.description, SUM(cost) FROM `billing_dataset.sampleinfotable` GROUP BY 1'
  ```
  `--dry_run` validates the SQL and reports exact bytes that would be processed at **$0 cost**.
- **Preview for free (`bq head`):** Viewing table metadata (`bq show`) or sampling rows (`bq head`) does not trigger a query job and incurs **$0 query cost**.

### 5.2 Real-World Cloud Billing Export
In production, instead of manually loading `.avro` files, you configure automated **Cloud Billing Export to BigQuery** in **Billing → Billing export**:
- Automatically streams daily/hourly **Standard usage cost** or **Detailed usage cost** (resource-level) data into a **date-partitioned** BigQuery table.
- Can be connected directly to **Looker Studio** for live FinOps / cost-allocation dashboards by project, service, SKU, or resource labels.

---

## Optional Cleanup

If running outside a temporary lab and you want to remove the dataset and table immediately (without waiting for the 1-day expiration):

```bash
bq rm -r -f -d "${PROJECT_ID}:${DATASET_ID}"
```
