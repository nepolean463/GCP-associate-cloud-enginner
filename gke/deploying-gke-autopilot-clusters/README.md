# Deploying GKE Autopilot Clusters — GUI, CLI (`gcloud` + `kubectl`) & Terraform Guide

This document provides the complete end-to-end **Google Cloud Console (GUI)**, **`gcloud` + `kubectl` CLI**, and **Terraform** Method of Procedure (MOP), architecture diagram, and ACE study notes for **Getting Started with Google Kubernetes Engine: Deploying GKE Autopilot Clusters**—covering provisioning a regional GKE Autopilot cluster (`autopilot-cluster-1`), deploying a 3-replica `nginx-1` sample workload, and inspecting cluster storage, workload revisions, events, Pod YAML, and logs.

---

## Lab Architecture Diagram

![Deploying GKE Autopilot Clusters & Sample Workload](../../images/gke-deploying-autopilot-clusters-diagram.png)

### Architecture & Object Hierarchy (Mermaid)

```mermaid
flowchart LR
    TOOLS["Provisioning (Console GUI / gcloud + kubectl / Terraform)"] --> CLUSTER

    subgraph CLUSTER["GKE Autopilot Cluster: autopilot-cluster-1 (Regional)"]
        direction TB
        DEP["Deployment: nginx-1 (nginx:latest, replicas: 3)"] --> RS["ReplicaSet"]
        RS --> P1["Pod 1 (Zone A Auto-Provisioned Node)"]
        RS --> P2["Pod 2 (Zone B Auto-Provisioned Node)"]
        RS --> P3["Pod 3 (Zone C Auto-Provisioned Node)"]
    end
```

---

## Prerequisites & Environment Setup

Set your lab Project ID and assigned GKE region before running CLI commands:

```bash
export PROJECT_ID="YOUR_PROJECT_ID"          # Replace with your lab Project ID
export REGION="us-central1"                  # Replace with your assigned REGION
export CLUSTER_NAME="autopilot-cluster-1"

gcloud config set project "$PROJECT_ID"
gcloud services enable container.googleapis.com
```

### Pre-Flight Checks

```bash
gcloud auth list
gcloud config list project
kubectl version --client
```

*(If `kubectl` or `gke-gcloud-auth-plugin` is not installed locally, run `gcloud components install kubectl gke-gcloud-auth-plugin` or use Google Cloud Shell where both are pre-installed.)*

---

## Task 1: Deploy a GKE Autopilot Cluster (`autopilot-cluster-1`)

### How GKE Autopilot Works
In **GKE Autopilot**, Google provisions and manages the control plane, worker nodes, node pools, autoscaling, OS patching, and security defaults automatically. You deploy Pods, and GKE provisions right-sized nodes on demand and bills per Pod resource requests (CPU/memory/ephemeral storage) rather than per VM node.

### GUI (Cloud Console)
1. Go to **Navigation menu → Kubernetes Engine → Clusters**.
2. Click **Create**.
3. Under **Autopilot: Google manages your cluster (Recommended)**, click **Configure** (if prompted by *Welcome to the new cluster creator*, click **Let's get started**).
4. Set:
   - **Cluster name:** `autopilot-cluster-1`
   - **Region:** select your assigned **`REGION`**
5. Leave the remaining settings at their defaults and click **Create**.
6. Wait for provisioning to finish (up to ~10–15 minutes).
7. Click **`autopilot-cluster-1`** to inspect cluster details, scroll down, and click the **Storage** tab to review storage classes and CSI drivers.

### CLI (`gcloud`)

```bash
# 1. Create the regional Autopilot cluster
gcloud container clusters create-auto "$CLUSTER_NAME" \
  --region="$REGION"

# 2. Fetch kubeconfig credentials for kubectl
gcloud container clusters get-credentials "$CLUSTER_NAME" \
  --region="$REGION"

# 3. Inspect cluster details and default StorageClasses
gcloud container clusters describe "$CLUSTER_NAME" --region="$REGION"
kubectl get storageclass
```

### Terraform Equivalent
Defined via `google_container_cluster` (`enable_autopilot = true`) in [`terraform/main.tf`](terraform/main.tf).

---

## Task 2: Deploy a Sample Workload (`nginx-1`)

Deploy 3 replicas of `nginx:latest` as a Kubernetes `Deployment` named `nginx-1`.

### GUI (Cloud Console)
1. Go to **Navigation menu → Kubernetes Engine → Workloads**.
2. Click **Create deployment**.
3. **Deployment name:** `nginx-1`
4. Keep the default container image **`nginx:latest`** (which creates **3** Pod replicas by default in the Console wizard).
5. Leave Configuration details at defaults and click **Deploy**.
6. Wait for the status to show **OK** / **3/3 pods ready**.

### CLI (`kubectl`)

**Imperative (quick one-liner):**
```bash
kubectl create deployment nginx-1 \
  --image=nginx:latest \
  --replicas=3
```

**Declarative (recommended GitOps/YAML approach using [`manifests/nginx-deployment.yaml`](manifests/nginx-deployment.yaml)):**
```bash
kubectl apply -f manifests/nginx-deployment.yaml
kubectl rollout status deployment/nginx-1
```

*(Note: In GKE Autopilot, new Pods remain `Pending` briefly while Autopilot provisions compute capacity, then transition to `Running`.)*

### Terraform Equivalent
Defined via `kubernetes_deployment_v1` in [`terraform/main.tf`](terraform/main.tf).

---

## Task 3: Inspect Workload Configurations, Revisions, Events, YAML & Pod Logs

### GUI (Cloud Console)
1. **Workload Overview:** Go to **Kubernetes Engine → Workloads → `nginx-1`** to see CPU/memory charts, logs links, and **Managed Pods**.
2. **Workload Tabs:**
   - **Details:** Pod spec, replica counts, and HorizontalPodAutoscaler (if configured).
   - **Revision History:** Revision numbers created by updates to the Deployment's Pod template.
   - **Events:** Kubernetes scheduling, pulling, and scaling events.
   - **YAML:** Complete Kubernetes Deployment manifest.
3. **Managed Pods Inspection:**
   - Return to **Overview → Managed Pods** and click one Pod name (`nginx-1-...`).
   - Inspect the **node** where the Pod is scheduled, resource utilization, **Events**, **Logs** (linked to Cloud Logging), and **YAML**.

### CLI (`kubectl` Equivalent)

```bash
# 1. Workload overview & details
kubectl get deployment nginx-1
kubectl describe deployment nginx-1

# 2. Revision History
kubectl rollout history deployment/nginx-1

# 3. Events (cluster/namespace events sorted by timestamp)
kubectl get events --sort-by='.lastTimestamp'

# 4. Complete Deployment YAML
kubectl get deployment nginx-1 -o yaml

# 5. List Managed Pods and see which Autopilot nodes/zones they run on
kubectl get pods -l app=nginx-1 -o wide
kubectl get nodes -o wide

# 6. Inspect a specific Pod's events, logs, and YAML
POD_NAME="$(kubectl get pods -l app=nginx-1 -o jsonpath='{.items[0].metadata.name}')"
kubectl describe pod "$POD_NAME"
kubectl logs "$POD_NAME"
kubectl get pod "$POD_NAME" -o yaml
```

---

## Terraform Equivalent (Cluster + Workload)

See [`terraform/`](terraform/README.md) for the declarative Terraform configuration using `hashicorp/google` and `hashicorp/kubernetes`:

- [`terraform/versions.tf`](terraform/versions.tf) — `google` + `kubernetes` provider wiring via `google_client_config`
- [`terraform/variables.tf`](terraform/variables.tf) — `project_id`, `region`, `cluster_name`, `deletion_protection`
- [`terraform/main.tf`](terraform/main.tf) — Enables `container.googleapis.com`, creates `autopilot-cluster-1`, and deploys `nginx-1`
- [`terraform/outputs.tf`](terraform/outputs.tf) — Cluster name, region, endpoint, and deployment name
- [`terraform/terraform.tfvars.example`](terraform/terraform.tfvars.example) — Sample variables

---

## ACE Exam Study Notes: GKE Autopilot vs. GKE Standard

| Feature | GKE Autopilot (`create-auto`) | GKE Standard (`create`) |
| :--- | :--- | :--- |
| **Node Management** | **Fully managed by Google** (no manual node pools) | **Customer-managed** node pools, machine types, & node OS |
| **Control Plane** | Regional (multi-zone HA by default) | Zonal (single control plane) or Regional |
| **Billing Model** | **Per Pod** (requested vCPU, memory, ephemeral storage) | **Per VM Node** (even if Pods don't use full node capacity) |
| **Security & Best Practices** | Workload Identity, Shielded nodes, hardened defaults enforced | Optional; configured by cluster admin |
| **When to Choose (Exam)** | Hands-off operations, cost aligned to Pod requests, standard apps | Custom kernel flags, privileged DaemonSets, specialized GPUs/custom node sizing |

### Key Commands for the ACE Exam
- Create Autopilot cluster: `gcloud container clusters create-auto <NAME> --region=<REGION>`
- Configure `kubectl`: `gcloud container clusters get-credentials <NAME> --region=<REGION>`
- Inspect Pods & logs: `kubectl get pods -o wide`, `kubectl describe pod <POD>`, `kubectl logs <POD>`

---

## Optional Cleanup

If created via Console or CLI:
```bash
kubectl delete deployment nginx-1
gcloud container clusters delete "$CLUSTER_NAME" --region="$REGION" --quiet
```

If provisioned via Terraform:
```bash
terraform -chdir=terraform destroy
```
