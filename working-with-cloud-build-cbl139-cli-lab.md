# Working with Cloud Build (CBL139) — GUI, CLI & Terraform Guide

This document provides the complete end-to-end **Google Cloud Console (GUI)**, **`gcloud` CLI**, and **Terraform** Method of Procedure (MOP), architecture diagram, and ACE study notes for **CBL139: Working with Cloud Build**—covering enabling Cloud Build & Artifact Registry APIs, creating a Docker container with `Dockerfile`, building and pushing images to Artifact Registry (`quickstart-docker-repo`), automating builds with `cloudbuild.yaml`, and testing automated failure handling with `cloudbuild2.yaml`.

---

## Lab Architecture Diagram

![Working with Cloud Build & Artifact Registry (CBL139)](images/working-with-cloud-build-cbl139-diagram.png)

### Build & Push Flow (Mermaid)

```mermaid
flowchart LR
    SRC["Source Dir (quickstart.sh, Dockerfile, cloudbuild*.yaml)"] -->|"gcloud builds submit"| CB["Cloud Build (Serverless CI)"]

    subgraph CB_STEPS["Build Pipelines"]
        T2["Task 2: --tag (Dockerfile build)"]
        T3["Task 3: --config cloudbuild.yaml"]
        T4["Task 4: --config cloudbuild2.yaml (Step 1 fails -> aborts push)"]
    end

    CB --> CB_STEPS
    T2 -->|"Push quickstart-image:tag1 (v1)"| AR["Artifact Registry: quickstart-docker-repo"]
    T3 -->|"Push quickstart-image:tag1 (v2)"| AR
    T4 -.->|"BUILD FAILURE (echo $? != 0)"| FAIL["No image pushed"]
```

---

## Prerequisites & Environment Setup

Set your lab Project ID and assigned Artifact Registry region (for example, `us-east1` or `us-central1`) before running commands:

```bash
export PROJECT_ID="YOUR_PROJECT_ID"      # Or "$DEVSHELL_PROJECT_ID" in Cloud Shell
export REGION="us-east1"                 # Replace with your lab's assigned REGION

gcloud config set project "$PROJECT_ID"
```

### Pre-Flight Checks

```bash
gcloud auth list
gcloud config list project
```

---

## Task 1: Confirm That Needed APIs Are Enabled

Enable both **Cloud Build API** (`cloudbuild.googleapis.com`) and **Artifact Registry API** (`artifactregistry.googleapis.com`).

### GUI (Cloud Console)
1. Go to **Navigation menu → APIs & Services → Library**.
2. Search for **Cloud Build**, open **Cloud Build API**, and click **Enable** if not already enabled.
3. Return to the Library search bar, search for **Artifact Registry**, open **Artifact Registry API**, and click **Enable** if not already enabled.

### CLI (`gcloud`)

```bash
gcloud services enable cloudbuild.googleapis.com artifactregistry.googleapis.com

# Verify both APIs are enabled
gcloud services list --enabled --filter="config.name:(cloudbuild.googleapis.com OR artifactregistry.googleapis.com)"
```

### Terraform Equivalent
Defined via `google_project_service` in [`terraform/working-with-cloud-build-cbl139/main.tf`](terraform/working-with-cloud-build-cbl139/main.tf).

---

## Task 2: Build Containers with a `Dockerfile` and Cloud Build

### 2.1 Create `quickstart.sh` and `Dockerfile`

```bash
cat > quickstart.sh <<'EOF'
#!/bin/sh
echo "Hello, world! The time is $(date)."
EOF

chmod +x quickstart.sh

cat > Dockerfile <<'EOF'
FROM alpine
COPY quickstart.sh /
CMD ["/quickstart.sh"]
EOF
```

### 2.2 Create the Artifact Registry Docker Repository (`quickstart-docker-repo`)

#### GUI (Cloud Console)
1. Search **Artifact Registry** in the top search bar → **Repositories → + Create Repository**.
2. **Name:** `quickstart-docker-repo` | **Format:** `Docker` | **Location type:** `Region` → **`$REGION`**.
3. **Description:** `Docker repository` → click **Create**.

#### CLI (`gcloud`)

```bash
gcloud artifacts repositories create quickstart-docker-repo \
  --repository-format=docker \
  --location="$REGION" \
  --description="Docker repository"
```

#### Terraform Equivalent
Defined via `google_artifact_registry_repository` in [`terraform/working-with-cloud-build-cbl139/main.tf`](terraform/working-with-cloud-build-cbl139/main.tf).

### 2.3 Build and Push with `gcloud builds submit --tag`

```bash
gcloud builds submit \
  --tag "${REGION}-docker.pkg.dev/${PROJECT_ID}/quickstart-docker-repo/quickstart-image:tag1"
```

*(Note: In Cloud Shell, you can also use `${DEVSHELL_PROJECT_ID}`.)*

#### Verify in GUI (Cloud Console)
- Search **Artifact Registry** → click **`quickstart-docker-repo`** → confirm **`quickstart-image`** (`tag1`) appears.

#### Verify in CLI (`gcloud`)

```bash
gcloud artifacts docker images list \
  "${REGION}-docker.pkg.dev/${PROJECT_ID}/quickstart-docker-repo" \
  --include-tags
```

---

## Task 3: Build Containers with a Build Configuration File (`cloudbuild.yaml`)

### 3.1 Create `cloudbuild.yaml`

Notice `$PROJECT_ID` is a built-in Cloud Build substitution variable populated automatically by Cloud Build during execution:

```bash
cat > cloudbuild.yaml <<EOF
steps:
- name: 'gcr.io/cloud-builders/docker'
  args: [ 'build', '-t', '${REGION}-docker.pkg.dev/\$PROJECT_ID/quickstart-docker-repo/quickstart-image:tag1', '.' ]
images:
- '${REGION}-docker.pkg.dev/\$PROJECT_ID/quickstart-docker-repo/quickstart-image:tag1'
EOF

cat cloudbuild.yaml
```

### 3.2 Submit the Build Using `cloudbuild.yaml`

```bash
gcloud builds submit --config cloudbuild.yaml
```

### 3.3 Verify Two Image Versions & Build History

#### GUI (Cloud Console)
1. Search **Artifact Registry** → **`quickstart-docker-repo`** → **`quickstart-image`** → confirm **two versions (digests)** are listed.
2. Search **Cloud Build** → **History** → confirm **two builds** appear, and click the top Build ID to inspect its build logs.

#### CLI (`gcloud`)

```bash
# Confirm 2 image digests exist in quickstart-docker-repo
gcloud artifacts docker images list \
  "${REGION}-docker.pkg.dev/${PROJECT_ID}/quickstart-docker-repo/quickstart-image" \
  --include-tags

# List Cloud Build history and view the latest build log
gcloud builds list --limit=5
LATEST_BUILD_ID="$(gcloud builds list --limit=1 --format='value(id)')"
gcloud builds log "$LATEST_BUILD_ID"
```

---

## Task 4: Test Containers Using a Build Configuration File (`cloudbuild2.yaml`)

### 4.1 Update `quickstart.sh` to Fail When Given an Argument

```bash
cat > quickstart.sh <<'EOF'
#!/bin/sh
if [ -z "$1" ]
then
  echo "Hello, world! The time is $(date)."
  exit 0
else
  exit 1
fi
EOF
```

### 4.2 Create `cloudbuild2.yaml` and Run the Test Pipeline

Step 0 builds `quickstart-image:tag1`, and Step 1 executes the newly built image with `args: ['fail']`:

```bash
cat > cloudbuild2.yaml <<EOF
steps:
- name: 'gcr.io/cloud-builders/docker'
  args: [ 'build', '-t', '${REGION}-docker.pkg.dev/\$PROJECT_ID/quickstart-docker-repo/quickstart-image:tag1', '.' ]
- name: '${REGION}-docker.pkg.dev/\$PROJECT_ID/quickstart-docker-repo/quickstart-image:tag1'
  args: ['fail']
images:
- '${REGION}-docker.pkg.dev/\$PROJECT_ID/quickstart-docker-repo/quickstart-image:tag1'
EOF

cat cloudbuild2.yaml
```

Submit `cloudbuild2.yaml` and inspect the shell exit status:

```bash
gcloud builds submit --config cloudbuild2.yaml
echo $?
```

**Expected output:**
- Cloud Build exits with `BUILD FAILURE: Build step failure: build step 1 ... completed with status "FAILURE"`.
- `echo $?` returns a **non-zero** exit code (so CI/CD wrapper scripts immediately detect the failed build), and Cloud Build **does not push** the `images:` artifact.

> **Why does the build log show `exec: "fail": executable file not found in $PATH`?**
> In Task 2, the `Dockerfile` uses `CMD ["/quickstart.sh"]` rather than `ENTRYPOINT ["/quickstart.sh"]`. When `cloudbuild2.yaml` passes `args: ['fail']`, Docker overrides `CMD` and tries to execute `fail` as a binary instead of passing `fail` as `$1` to `/quickstart.sh`. Both ways cause Step 1 to fail with a non-zero exit code for the lab check; in production, use `ENTRYPOINT ["/quickstart.sh"]` when you want `args` passed to your script as arguments.

---

## Terraform Equivalent (Infrastructure Setup)

See [`terraform/working-with-cloud-build-cbl139/`](terraform/working-with-cloud-build-cbl139/README.md) for the declarative Terraform configuration (`google_project_service` + `google_artifact_registry_repository`) along with parameterized `app/` build files using Cloud Build `_REGION` substitutions:

- [`versions.tf`](terraform/working-with-cloud-build-cbl139/versions.tf)
- [`variables.tf`](terraform/working-with-cloud-build-cbl139/variables.tf)
- [`main.tf`](terraform/working-with-cloud-build-cbl139/main.tf)
- [`outputs.tf`](terraform/working-with-cloud-build-cbl139/outputs.tf)
- [`terraform.tfvars.example`](terraform/working-with-cloud-build-cbl139/terraform.tfvars.example)
- [`app/`](terraform/working-with-cloud-build-cbl139/app/Dockerfile) (`quickstart.sh`, `Dockerfile`, `cloudbuild.yaml`, `cloudbuild2.yaml`)

---

## ACE Exam Study Notes & Production Best Practices

| Concept | Key Takeaway |
| :--- | :--- |
| **`gcloud builds submit --tag`** | Uploads the current directory (respecting `.gcloudignore`) to Cloud Build, runs `docker build`, and pushes directly without needing a `cloudbuild.yaml` |
| **`images:` in `cloudbuild.yaml`** | Cloud Build pushes listed images to Artifact Registry **only if all `steps:` succeed** |
| **Built-in Substitutions** | `$PROJECT_ID`, `$BUILD_ID`, `$COMMIT_SHA`, `$BRANCH_NAME`, `$SHORT_SHA`; user-defined substitutions start with an underscore (e.g. `$_REGION`) |
| **Artifact Registry vs. `gcr.io`** | Use `<REGION>-docker.pkg.dev/<PROJECT>/<REPO>/<IMAGE>:<TAG>` (Artifact Registry); legacy Container Registry (`gcr.io`) is deprecated |
| **`CMD` vs. `ENTRYPOINT`** | Use `ENTRYPOINT ["/script.sh"]` if build steps pass arguments (`args: [...]`) to the script; `args` replaces `CMD` |

### Production Best Practices
- **Automated Triggers (`google_cloudbuild_trigger`):** Connect Cloud Build to GitHub/Cloud Source Repositories so builds run automatically on `git push` or Pull Requests instead of manual `gcloud builds submit`.
- **Least-Privilege Service Account:** Configure a dedicated Cloud Build service account (`roles/artifactregistry.writer`, `roles/logging.logWriter`) rather than granting broad Editor permissions to the default service account.
- **Artifact Registry Cleanup Policies & Immutable Tags:** Tag releases with `${SHORT_SHA}` or semantic versions instead of overwriting `:tag1`, and enable `cleanup_policies` on the repository to prune old untagged digests.

---

## Optional Cleanup

If running outside a temporary Qwiklabs project:

```bash
gcloud artifacts repositories delete quickstart-docker-repo --location="$REGION" --quiet
```

Or if provisioned via Terraform:
```bash
terraform -chdir=terraform/working-with-cloud-build-cbl139 destroy
```
