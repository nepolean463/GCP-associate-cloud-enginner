# Exploring IAM (CBL003) — End-to-End CLI Guide (MOP)

This document provides the complete end-to-end `gcloud` CLI Method of Procedure (MOP) for **CBL003: Exploring IAM**—covering exploring project IAM bindings, creating a Cloud Storage bucket and test object (`sample.txt`), revoking and re-granting scoped IAM permissions (`roles/viewer` → `roles/storage.objectViewer`) for a second user, configuring the **Service Account User** role (`roles/iam.serviceAccountUser`) and `roles/compute.instanceAdmin.v1` for `altostrat.com`, deploying a Compute Engine VM (`demoiam`) with the `read-bucket-objects` service account, and testing least-privilege Cloud Storage read vs. write access from the VM.

---

## Prerequisites & Environment Setup

Set your lab project ID, region, zone, multi-region location (`US`, `EU`, or `ASIA`), unique bucket name, and both Qwiklabs usernames before running the steps below:

```bash
export PROJECT_ID="qwiklabs-gcp-01-a8f40b2a9a76"
export REGION="europe-west4"
export ZONE="europe-west4-b"
export LOCATION="EU"
export BUCKET_NAME="${PROJECT_ID}-iam-lab"

export USER_1="student-01-9f5527a9973f@qwiklabs.net"
export USER_2="student-01-5af6ebe6254b@qwiklabs.net"

gcloud config set project "$PROJECT_ID"
```

> **Important:** Remain signed in as **Username 1** (`$USER_1`) in your primary session until you are completely finished testing **Username 2** (`$USER_2`). Signing out of Username 1 can cause Google Skills to delete Username 2.

---

## Task 1: Setup for Two Users (`USER_1` and `USER_2`)

- **Session 1 (`USER_1`):** Open Cloud Console / Cloud Shell signed in with **Username 1** (Project Owner).
- **Session 2 (`USER_2`):** Open a second browser tab (or incognito tab via **Add account**), sign in with **Username 2**, and optionally open Cloud Shell in that tab to run `USER_2` verification commands.

*(Tip: If running both from a local `gcloud` CLI, you can authenticate `USER_2` alongside `USER_1` with `gcloud auth login` and pass `--account="$USER_2"` on Username 2's test commands, keeping `USER_1` as your active default account.)*

Verify active accounts:

```bash
gcloud auth list
```

---

## Task 2: Explore the IAM Console & Roles (via CLI)

### 2.1 View the project IAM policy and compare `USER_1` vs. `USER_2`

```bash
# View all IAM bindings for the project
gcloud projects get-iam-policy "$PROJECT_ID"

# Filter specifically for Username 1 and Username 2 roles
gcloud projects get-iam-policy "$PROJECT_ID" \
  --flatten="bindings[].members" \
  --format="table(bindings.role,bindings.members)" \
  --filter="bindings.members:($USER_1 OR $USER_2)"
```

Expected initial roles:
- `USER_1` → `roles/owner`
- `USER_2` → `roles/viewer` (read-only access; cannot edit project IAM policies)

### 2.2 Browse available IAM roles (optional)

```bash
# List predefined Storage and Compute roles
gcloud iam roles list --filter="name:(storage OR compute)" --format="table(name,title)"
```

---

## Task 3: Prepare a Cloud Storage Bucket and `sample.txt`

Run as **`USER_1`**:

### 3.1 Create the multi-region bucket with public access prevention

```bash
gcloud storage buckets create "gs://$BUCKET_NAME" \
  --location="$LOCATION" \
  --uniform-bucket-level-access \
  --public-access-prevention
```

### 3.2 Create and upload `sample.txt`

```bash
echo "Sample file for Exploring IAM lab" > sample.txt
gcloud storage cp sample.txt "gs://$BUCKET_NAME/sample.txt"
gcloud storage ls "gs://$BUCKET_NAME"
```

### 3.3 Verify `USER_2` has project Viewer access

Run from **Username 2's Cloud Shell** (or with `--account="$USER_2"` if authenticated locally):

```bash
gcloud storage ls "gs://$BUCKET_NAME"
```

**Expected result:** Succeeds (`gs://<BUCKET_NAME>/sample.txt`) because `USER_2` currently has `roles/viewer` on the project.

---

## Task 4: Remove Project Viewer Access for `USER_2`

### 4.1 Remove `roles/viewer` from `USER_2` (run as `USER_1`)

> **Warning:** Double-check that you are removing `$USER_2` and **not** `$USER_1`.

```bash
gcloud projects remove-iam-policy-binding "$PROJECT_ID" \
  --member="user:$USER_2" \
  --role="roles/viewer"
```

Verify `USER_2` no longer appears in the project IAM policy:

```bash
gcloud projects get-iam-policy "$PROJECT_ID" \
  --flatten="bindings[].members" \
  --format="table(bindings.role,bindings.members)" \
  --filter="bindings.members:$USER_2"
```

Expected output: `Listed 0 items.`

### 4.2 Verify `USER_2` has lost project and bucket access

Run from **Username 2's Cloud Shell** (or with `--account="$USER_2"`):

```bash
gcloud storage ls "gs://$BUCKET_NAME"
```

**Expected result:** Fails with a permission error (`PERMISSION_DENIED` / `403`) because `USER_2` no longer has any role on `$PROJECT_ID`. *(IAM changes can take up to ~60 seconds to propagate.)*

---

## Task 5: Grant Scoped Cloud Storage Access (`Storage Object Viewer`)

### 5.1 Grant `roles/storage.objectViewer` to `USER_2` (run as `USER_1`)

```bash
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="user:$USER_2" \
  --role="roles/storage.objectViewer"
```

### 5.2 Verify `USER_2` can list/read Cloud Storage objects (but not project Console resources)

Run from **Username 2's Cloud Shell** (or with `--account="$USER_2"`):

```bash
gcloud storage ls "gs://$BUCKET_NAME"
```

**Expected result:** Succeeds (`gs://<BUCKET_NAME>/sample.txt`), even though `USER_2` still lacks `roles/viewer` to browse the project in the Cloud Console.

*(You can close Username 2's browser/Cloud Shell tab now; the remaining tasks are performed as **Username 1**.)*

---

## Task 6: Set Up the Service Account User & Create `demoiam`

Run all steps below as **`USER_1`**.

### 6.1 Grant `Storage Object Viewer` to `read-bucket-objects` on the project

The `read-bucket-objects@${PROJECT_ID}.iam.gserviceaccount.com` service account is pre-created by the lab. Verify it exists, then grant it `roles/storage.objectViewer`:

```bash
export SA_EMAIL="read-bucket-objects@${PROJECT_ID}.iam.gserviceaccount.com"

gcloud iam service-accounts list --filter="email=$SA_EMAIL"

gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:$SA_EMAIL" \
  --role="roles/storage.objectViewer"
```

### 6.2 Grant `Service Account User` (`roles/iam.serviceAccountUser`) to `altostrat.com` on `read-bucket-objects`

This is a **service-account-level** IAM binding (allowing principals in `altostrat.com` to attach/act as `read-bucket-objects` on a VM):

```bash
gcloud iam service-accounts add-iam-policy-binding "$SA_EMAIL" \
  --member="domain:altostrat.com" \
  --role="roles/iam.serviceAccountUser"
```

Verify the IAM policy on the service account:

```bash
gcloud iam service-accounts get-iam-policy "$SA_EMAIL"
```

### 6.3 Grant `Compute Instance Admin (v1)` to `altostrat.com` on the project

```bash
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="domain:altostrat.com" \
  --role="roles/compute.instanceAdmin.v1"
```

### 6.4 Create the `demoiam` VM using `read-bucket-objects` and Storage Read/Write scope

```bash
gcloud compute instances create demoiam \
  --zone="$ZONE" \
  --machine-type=e2-micro \
  --image-family=debian-12 \
  --image-project=debian-cloud \
  --service-account="$SA_EMAIL" \
  --scopes=default,storage-rw
```

Verify `demoiam`'s attached service account and scopes:

```bash
gcloud compute instances describe demoiam --zone="$ZONE" \
  --format="yaml(name,zone,serviceAccounts)"
```

---

## Task 7: Explore the Service Account User Role on `demoiam`

### 7.1 SSH into `demoiam` and test Compute vs. Cloud Storage access

```bash
gcloud compute ssh demoiam --zone="$ZONE"
```

Inside the `demoiam` SSH session:

1. **Test Compute Engine access (expected to fail):**
   ```bash
   gcloud compute instances list
   ```
   **Expected output:** `WARNING: Some requests did not succeed. - Request had insufficient authentication scopes.` (The VM lacks both Compute API scope and `compute.instances.list` IAM permission on `read-bucket-objects`.)

2. **Download `sample.txt` from Cloud Storage (expected to succeed):**
   ```bash
   gcloud storage cp "gs://<BUCKET_NAME>/sample.txt" .
   ```
   *(Replace `<BUCKET_NAME>` with your `$BUCKET_NAME` value. This succeeds because `read-bucket-objects` has `roles/storage.objectViewer`.)*

3. **Rename and try uploading `sample2.txt` (expected to fail with `403`):**
   ```bash
   mv sample.txt sample2.txt
   gcloud storage cp sample2.txt "gs://<BUCKET_NAME>"
   ```
   **Expected output:** `HTTPError 403` / `Caller does not have storage.objects.create access`—even though the VM has `storage-rw` access scope, IAM permissions (`roles/storage.objectViewer`) only allow reading, not creating objects.

### 7.2 Change `read-bucket-objects` role from `Storage Object Viewer` to `Storage Object Creator`

From your **Cloud Shell / local terminal** (as `USER_1`), replace `roles/storage.objectViewer` with `roles/storage.objectCreator`:

```bash
gcloud projects remove-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:$SA_EMAIL" \
  --role="roles/storage.objectViewer"

gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:$SA_EMAIL" \
  --role="roles/storage.objectCreator"
```

### 7.3 Retry the upload from `demoiam`

Return to the `demoiam` SSH session and run the copy command again *(wait ~15–30 seconds if IAM propagation is still in progress)*:

```bash
gcloud storage cp sample2.txt "gs://<BUCKET_NAME>"
```

**Expected result:** Succeeds because `read-bucket-objects` now has `roles/storage.objectCreator` (which grants `storage.objects.create`) and the VM has `storage-rw` access scope.

Exit the `demoiam` SSH session:

```bash
exit
```

Verify `sample2.txt` exists in the bucket from your `USER_1` terminal:

```bash
gcloud storage ls "gs://$BUCKET_NAME"
```

---

## Task 8: Review Summary

| Identity / Resource | Role / Binding | Scope / Level | Effective Access |
| :--- | :--- | :--- | :--- |
| **`USER_2`** (initial) | `roles/viewer` | Project | Read-only access to project & buckets |
| **`USER_2`** (Task 4) | *(removed)* | Project | No access (`403` / `PERMISSION_DENIED`) |
| **`USER_2`** (Task 5) | `roles/storage.objectViewer` | Project | Can list/read GCS objects via CLI; no Console project Viewer |
| **`domain:altostrat.com`** | `roles/iam.serviceAccountUser` | Service Account (`read-bucket-objects`) | Can attach `read-bucket-objects` to VMs |
| **`domain:altostrat.com`** | `roles/compute.instanceAdmin.v1` | Project | Can create/manage Compute Engine VM instances |
| **`read-bucket-objects`** (Task 6) | `roles/storage.objectViewer` | Project | VM `demoiam` can read `sample.txt`, cannot list VMs or upload |
| **`read-bucket-objects`** (Task 7.2) | `roles/storage.objectCreator` | Project | VM `demoiam` can upload `sample2.txt` (`storage.objects.create`) |

> **Key Takeaway:** Effective permissions from a Compute Engine VM are the **intersection** of the VM's **OAuth access scopes** (`--scopes`) and the attached service account's **IAM roles**.

---

## Optional Cleanup

If running outside a temporary lab and you want to tear down the created resources and IAM bindings:

```bash
# Delete VM instance and local sample file
gcloud compute instances delete demoiam --zone="$ZONE" --quiet
rm -f sample.txt

# Delete Cloud Storage bucket and objects
gcloud storage rm -r "gs://$BUCKET_NAME"

# Remove lab IAM bindings
gcloud projects remove-iam-policy-binding "$PROJECT_ID" \
  --member="user:$USER_2" --role="roles/storage.objectViewer" --quiet
gcloud projects remove-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:$SA_EMAIL" --role="roles/storage.objectCreator" --quiet
gcloud projects remove-iam-policy-binding "$PROJECT_ID" \
  --member="domain:altostrat.com" --role="roles/compute.instanceAdmin.v1" --quiet
gcloud iam service-accounts remove-iam-policy-binding "$SA_EMAIL" \
  --member="domain:altostrat.com" --role="roles/iam.serviceAccountUser" --quiet
```
