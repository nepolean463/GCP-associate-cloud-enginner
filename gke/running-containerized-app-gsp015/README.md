# Running a Containerized App on Google Kubernetes Engine (GSP015) — GUI, CLI & Terraform Guide

This document provides the complete end-to-end **`gcloud` + `kubectl` CLI**, **Google Cloud Console (GUI)**, **Kubernetes YAML**, and **Terraform** Method of Procedure (MOP), architecture diagram, and ACE study notes for **GSP015: Running a Containerized App on Google Kubernetes Engine**—covering creating a 3-node Standard zonal GKE cluster (`hello-world`), building and pushing the Go `hello-app:1.0` container image, deploying it to GKE, and exposing it externally via a Kubernetes `LoadBalancer` Service.

---

## Lab Architecture Diagram

![Running a Containerized App on Google Kubernetes Engine (GSP015)](../../images/gke-running-containerized-app-gsp015-diagram.png)

### Build, Deploy & Expose Flow (Mermaid)

```mermaid
flowchart LR
    SRC["Go App + Dockerfile (hello-app)"] -->|"docker build"| IMG["Local Image: hello-app:1.0"]
    IMG -->|"gcloud docker -- push"| REG["Artifact Registry (gcr.io/$PROJECT_ID/hello-app:1.0)"]
    REG -->|"Image pull"| POD["Pod: hello-app (port 8080) on 3-Node GKE hello-world"]
    CLIENT["External Browser (:80)"] -->|"GCP Network Load Balancer"| SVC["Service: hello-app (type: LoadBalancer, 80 -> 8080)"]
    SVC --> POD
```

---

## Prerequisites & Environment Setup

Set your lab Project ID and assigned compute zone before running commands:

```bash
export PROJECT_ID="YOUR_PROJECT_ID"      # Or "$DEVSHELL_PROJECT_ID" in Cloud Shell
export ZONE="us-central1-a"              # Replace with your lab's assigned ZONE

gcloud config set project "$PROJECT_ID"
gcloud config set compute/zone "$ZONE"
```

### Pre-Flight Checks

```bash
gcloud auth list
gcloud config list project
gcloud config get-value compute/zone
```

---

## Task 1: Create a Standard Zonal GKE Cluster (`hello-world`)

By default, `gcloud container clusters create` provisions a **Standard** zonal cluster with **3** `e2-medium` Compute Engine nodes in your configured `compute/zone` and writes `kubeconfig` credentials automatically.

### CLI (`gcloud`)

```bash
# Ensure Compute Engine and Kubernetes Engine APIs are enabled
gcloud services enable compute.googleapis.com container.googleapis.com

# Set zone and create the 3-node Standard GKE cluster
gcloud config set compute/zone "$ZONE"
gcloud container clusters create hello-world

# Verify cluster status and node readiness
gcloud container clusters list
kubectl get nodes
```

### GUI (Cloud Console)
1. Go to **Navigation menu → Kubernetes Engine → Clusters → Create**.
2. Click **Switch to Standard cluster** (top right of the modal, since Autopilot is selected by default).
3. Set **Name:** `hello-world`, **Location type:** `Zonal` → **`$ZONE`**.
4. Under **Node Pools → default-pool**, confirm **Number of nodes:** `3` and **Nodes → Machine type:** `e2-medium`.
5. Click **Create**.

### Terraform Equivalent
Defined via `google_container_cluster` (`initial_node_count = 3`) in [`terraform/main.tf`](terraform/main.tf).

---

## Task 2 & 3: Build and Publish the `hello-app` Container Image

### 3.1 Clone the Sample Repository & Inspect `Dockerfile`

```bash
git clone https://github.com/GoogleCloudPlatform/kubernetes-engine-samples
cd kubernetes-engine-samples/quickstarts/hello-app
cat Dockerfile
```

The multi-stage Go `Dockerfile` compiles the binary in `golang:1.26.2` and copies only `/hello-app` into a minimal `gcr.io/distroless/static-debian12` image listening on `PORT=8080` as `nonroot`.

### 3.2 Build the Docker Image

*(Note: The lab manual uses `$DEVSHELL_PROJECT_ID`, which is only populated inside Google Cloud Shell. On a local workstation, use `${PROJECT_ID}`.)*

```bash
docker build -t "gcr.io/${PROJECT_ID}/hello-app:1.0" .
```

### 3.3 Push the Image to Artifact Registry (`gcr.io` compatibility)

```bash
# Exact lab command:
gcloud docker -- push "gcr.io/${PROJECT_ID}/hello-app:1.0"
```

> **Modern GCP Note:**
> - `gcloud docker -- push` is legacy syntax; in modern workflows, run `gcloud auth configure-docker` once and use `docker push`.
> - Legacy `gcr.io` is deprecated in favor of regional **Artifact Registry** (`<REGION>-docker.pkg.dev/<PROJECT_ID>/<REPO>/hello-app:1.0`); Qwiklabs projects automatically route `gcr.io/$PROJECT_ID/...` pushes to Artifact Registry's `gcr.io` host repository.
> - If Docker is not installed locally, you can build and push remotely with Cloud Build:
>   `gcloud builds submit --tag "gcr.io/${PROJECT_ID}/hello-app:1.0"`

---

## Task 4: Deploy and Expose `hello-app`

### 4.1 Create the `hello-app` Deployment

#### CLI (`kubectl` Imperative — exact lab step)
```bash
kubectl create deployment hello-app --image="gcr.io/${PROJECT_ID}/hello-app:1.0"
kubectl get deployments
kubectl get pods
```

#### CLI (`kubectl` Declarative YAML)
Replace `PROJECT_ID` in [`manifests/hello-app-deployment.yaml`](manifests/hello-app-deployment.yaml) and apply:
```bash
sed "s/PROJECT_ID/${PROJECT_ID}/g" manifests/hello-app-deployment.yaml | kubectl apply -f -
```

#### GUI (Cloud Console)
1. Go to **Kubernetes Engine → Workloads → Create deployment**.
2. Set **Deployment name:** `hello-app`, **Existing container image:** `gcr.io/<PROJECT_ID>/hello-app:1.0`, **Replicas:** `1` → **Deploy**.

### 4.2 Expose `hello-app` Externally via a `LoadBalancer` Service

`kubectl expose --type=LoadBalancer` provisions a Kubernetes `Service`, a **Google Cloud Network Load Balancer** (regional passthrough NLB) with an external IP, and VPC firewall rules allowing port `80` traffic to cluster nodes (which forward to container port `8080`).

#### CLI (`kubectl` Imperative — exact lab step)
```bash
kubectl expose deployment hello-app \
  --name=hello-app \
  --type=LoadBalancer \
  --port=80 \
  --target-port=8080

# Wait until EXTERNAL-IP changes from <pending> to a public IPv4 address
kubectl get svc hello-app --watch
```

#### CLI (`kubectl` Declarative YAML)
```bash
kubectl apply -f manifests/hello-app-service.yaml
kubectl get svc hello-app
```

#### GUI (Cloud Console)
1. Open **Kubernetes Engine → Workloads → `hello-app` → Actions → Expose**.
2. Set **Port:** `80`, **Target port:** `8080`, **Service type:** `Load balancer`, **Service name:** `hello-app` → **Expose**.
3. Go to **Gateways, Services & Ingress → Services** and click the `hello-app` **External endpoint** link.

### 4.3 Verify the Running App

```bash
EXTERNAL_IP="$(kubectl get svc hello-app -o jsonpath='{.status.loadBalancer.ingress[0].ip}')"
curl "http://${EXTERNAL_IP}"
```

Open `http://<EXTERNAL_IP>` in a browser to see the `Hello, world!` response, version (`1.0.0`), and Pod hostname.

---

## Task 5: Lab Knowledge Check Answers

1. **`docker push` publishes the container image in Google Cloud to ____.**
   - **Answer:** **Artifact Registry**
2. **Kubernetes is an open-source container-orchestration system for automating deployment, scaling and management of containerized applications.**
   - **Answer:** **True**
3. **In Kubernetes environment, `kubectl expose` creates a ____, the forwarding rules for the load balancer, and the firewall rules that allow external traffic to be sent to the pod.**
   - **Answer:** **Service**

---

## GitHub Container Registry Alternative (`ghcr.io/nepolean463/gcp-associate-cloud-enginner`)

Instead of pushing only to `gcr.io`, you can build, tag, and push the `hello-app` image to **GitHub Container Registry (`ghcr.io`)** linked directly to your existing **`GCP-associate-cloud-enginner`** repository, and deploy it to GKE.

### GitHub Container Registry URI Format
```text
ghcr.io/nepolean463/gcp-associate-cloud-enginner/hello-app:1.0
```
*(Docker/OCI image names must be **all lowercase**, so `GCP-associate-cloud-enginner` becomes `gcp-associate-cloud-enginner`. Adding `--label "org.opencontainers.image.source=https://github.com/nepolean463/GCP-associate-cloud-enginner"` links the pushed package to your repo's **Packages** sidebar on GitHub.)*

### 1. Required GitHub PAT Scopes
1. On GitHub, go to **Settings → Developer settings → Personal access tokens → Tokens (classic)**.
2. Generate (or reuse) a token with **`write:packages`** and **`read:packages`** (add **`delete:packages`** if you want to clean up old versions).

### 2. Build, Tag, and Push to `ghcr.io`

```bash
export GITHUB_USER="nepolean463"
export GHCR_IMAGE="ghcr.io/nepolean463/gcp-associate-cloud-enginner/hello-app:1.0"

# Authenticate Docker to GitHub Container Registry (paste your GitHub PAT when prompted)
docker login ghcr.io -u "$GITHUB_USER"

# Option A: Build directly with the ghcr.io tag and repo source label (from kubernetes-engine-samples/quickstarts/hello-app)
docker build \
  --label "org.opencontainers.image.source=https://github.com/nepolean463/GCP-associate-cloud-enginner" \
  -t "$GHCR_IMAGE" .

# Option B: Or re-tag an image you already built in Task 3
# docker tag "gcr.io/${PROJECT_ID}/hello-app:1.0" "$GHCR_IMAGE"

# Push to GitHub Container Registry
docker push "$GHCR_IMAGE"
```

### 3. Deploy the `ghcr.io` Image to GKE

*(By default, new GitHub Packages are **Private**. You can switch visibility to **Public** under **GitHub Profile → Packages → `gcp-associate-cloud-enginner/hello-app` → Package settings → Change visibility**, or keep it Private and use an `imagePullSecret`.)*

- **If the GitHub package is Public:** GKE nodes can pull `$GHCR_IMAGE` directly:
  ```bash
  kubectl create deployment hello-app --image="$GHCR_IMAGE"
  # Or update an existing hello-app deployment:
  # kubectl set image deployment/hello-app hello-app="$GHCR_IMAGE"
  ```
- **If the GitHub package is Private:** Create a Kubernetes `imagePullSecret` using a GitHub PAT with `read:packages` scope and apply [`manifests/hello-app-ghcr-deployment.yaml`](manifests/hello-app-ghcr-deployment.yaml):
  ```bash
  kubectl create secret docker-registry ghcr-regcred \
    --docker-server=ghcr.io \
    --docker-username="nepolean463" \
    --docker-password="<GITHUB_READ_PACKAGES_PAT>"

  kubectl apply -f manifests/hello-app-ghcr-deployment.yaml
  ```

### 4. (Optional) Automate Build & Push with GitHub Actions
Add `.github/workflows/build-push-ghcr.yml` to build and push automatically on `push` using GitHub's built-in `${{ secrets.GITHUB_TOKEN }}` (no manual PAT needed):

```yaml
name: Build and Push to GHCR
on:
  push:
    branches: [main]
jobs:
  docker:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      packages: write
    steps:
      - uses: actions/checkout@v4
      - uses: docker/login-action@v3
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}
      - uses: docker/build-push-action@v6
        with:
          context: .
          push: true
          tags: ghcr.io/nepolean463/gcp-associate-cloud-enginner/hello-app:${{ github.sha }}
```

---

## Terraform Equivalent (Cluster + Deployment + LoadBalancer Service)

See [`terraform/`](terraform/README.md) for the declarative Terraform implementation (`google_container_cluster` + `kubernetes_deployment_v1` + `kubernetes_service_v1`):

- [`terraform/versions.tf`](terraform/versions.tf)
- [`terraform/variables.tf`](terraform/variables.tf)
- [`terraform/main.tf`](terraform/main.tf)
- [`terraform/outputs.tf`](terraform/outputs.tf)
- [`terraform/terraform.tfvars.example`](terraform/terraform.tfvars.example)

---

## ACE Exam Study Notes & Production Best Practices

| Concept | Key Takeaway |
| :--- | :--- |
| **`gcloud container clusters create`** | Creates a **Standard** cluster (3 nodes by default); use `create-auto` for **Autopilot** |
| **`--port` vs. `--target-port`** | `--port=80` is the external LoadBalancer / Service port; `--target-port=8080` is the container port inside the Pod |
| **`Service` Types** | `ClusterIP` (internal only), `NodePort` (each node's IP + port `30000–32767`), `LoadBalancer` (provisions Cloud NLB + external IP) |
| **GKE Terraform Node Pools** | In production Terraform, set `remove_default_node_pool = true` + `initial_node_count = 1` on `google_container_cluster` and manage nodes via separate `google_container_node_pool` resources so pool upgrades don't recreate the cluster |
| **Artifact Registry vs. `gcr.io`** | Use `<REGION>-docker.pkg.dev/<PROJECT>/<REPO>/<IMAGE>:<TAG>` + `gcloud auth configure-docker <REGION>-docker.pkg.dev` in new projects |

---

## Optional Cleanup

If created via CLI or Console:
```bash
kubectl delete svc hello-app
kubectl delete deployment hello-app
gcloud container clusters delete hello-world --zone="$ZONE" --quiet
```

If provisioned via Terraform:
```bash
terraform -chdir=terraform destroy
```
