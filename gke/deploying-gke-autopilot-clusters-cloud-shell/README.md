# Deploying GKE Autopilot Clusters from Cloud Shell — GUI, CLI & Terraform Guide

This document provides the complete end-to-end **`gcloud` + `kubectl` CLI**, **Google Cloud Console (GUI)**, **Kubernetes YAML**, and **Terraform** Method of Procedure (MOP), architecture diagram, and ACE study notes for **Deploying GKE Autopilot Clusters from Cloud Shell**—covering creating an Autopilot cluster (`autopilot-cluster-1`), inspecting `~/.kube/config` and `kubectl` contexts, deploying `nginx-1`, copying static files into a Pod, exposing a `LoadBalancer` Service, deploying a Pod from YAML (`new-nginx`), and live Pod introspection (`exec`, `port-forward`, and streaming `logs`).

---

## Lab Architecture Diagram

![Deploying GKE Autopilot Clusters from Cloud Shell](../../images/gke-autopilot-cloud-shell-diagram.png)

### Workflow Overview (Mermaid)

```mermaid
flowchart LR
    CS["Cloud Shell / CLI"] -->|"1. gcloud create-auto + get-credentials"| KUBE["~/.kube/config (gke_PROJECT_REGION_autopilot-cluster-1)"]
    KUBE -->|"2. kubectl create / apply / exec / port-forward / logs"| GKE["GKE Autopilot: autopilot-cluster-1"]

    subgraph GKE["GKE Autopilot Cluster"]
        POD1["Deployment: nginx-1 -> Pod + test.html (kubectl cp)"]
        SVC["Service: LoadBalancer (:80 -> :80)"]
        POD2["YAML Pod: new-nginx (exec + port-forward 10081:80)"]
        SVC --> POD1
    end
```

---

## Prerequisites & Environment Setup

Set your lab Project ID, assigned region, and cluster name before running commands:

```bash
export PROJECT_ID="qwiklabs-gcp-02-7ec1017d3c8d" # Or "$DEVSHELL_PROJECT_ID" in Cloud Shell
export my_region="europe-west1"              # Assigned lab Region
export my_cluster="autopilot-cluster-1"

gcloud config set project "$PROJECT_ID"
gcloud services enable container.googleapis.com
```

---

## Task 1: Deploy a GKE Autopilot Cluster (`autopilot-cluster-1`)

### CLI (`gcloud`)

```bash
export my_region="europe-west1"              # Assigned lab Region
export my_cluster="autopilot-cluster-1"

gcloud container clusters create-auto "$my_cluster" --region "$my_region"
```

### GUI (Cloud Console Equivalent)
1. Go to **Navigation menu → Kubernetes Engine → Clusters → Create**.
2. Select **Autopilot → Configure**, set **Cluster name:** `autopilot-cluster-1`, **Region:** `$my_region` → **Create**.
3. Wait for status **Running** (green checkmark).

### Terraform Equivalent
Defined via `google_container_cluster` (`enable_autopilot = true`) in [`terraform/main.tf`](terraform/main.tf).

---

## Task 2: Connect to the Cluster & Inspect `kubeconfig`

```bash
gcloud container clusters get-credentials "$my_cluster" --region "$my_region"
```

- Writes cluster endpoint, CA certificate, and OAuth2 auth plugin (`gke-gcloud-auth-plugin`) details into `~/.kube/config` and sets `current-context`.
- Inspect the raw file:
  ```bash
  cat ~/.kube/config   # or: nano ~/.kube/config (CTRL+X to exit)
  ```

*(Note: Running `create-auto` from the same machine automatically populates `~/.kube/config`, while `get-credentials` is required when connecting from a new machine or switching between clusters.)*

---

## Task 3: Use `kubectl` to Inspect Contexts & Cluster Info

```bash
# 1. Print kubeconfig with sensitive certs redacted
kubectl config view

# 2. Show control plane and built-in add-on endpoints (KubeDNS, Metrics Server)
kubectl cluster-info

# 3. Print active context and list all contexts
kubectl config current-context
kubectl config get-contexts

# 4. Explicitly switch active context (format: gke_<PROJECT_ID>_<REGION>_<CLUSTER>)
kubectl config use-context "gke_${PROJECT_ID}_${my_region}_${my_cluster}"

# 5. Enable bash tab-completion for kubectl
source <(kubectl completion bash)
```

---

## Task 4: Deploy, Monitor, Copy Files & Expose `nginx-1`

### 4.1 Deploy `nginx-1` and Check Pod Status

```bash
kubectl create deployment --image nginx nginx-1
kubectl get pods --watch
```

*(In **GUI:** **Kubernetes Engine → Workloads → Create deployment** → name `nginx-1`, image `nginx`.)*

### 4.2 Metrics Server & Resource Usage (`kubectl top`)

```bash
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
kubectl top node
kubectl top pods
```

> **GKE Autopilot Note:** GKE Autopilot clusters already run a Google-managed `metrics-server` in `kube-system`. On newer Autopilot clusters, applying the upstream `metrics-server` YAML may return a warning or admission error on `kube-system`, while `kubectl top node` / `kubectl top pods` already work natively once metrics populate (~1–2 minutes).

### 4.3 Describe the Pod & Copy `test.html` into the Container

```bash
export my_nginx_pod="$(kubectl get pods -l app=nginx-1 -o jsonpath='{.items[0].metadata.name}')"
echo "$my_nginx_pod"

kubectl describe pod "$my_nginx_pod"

cat > ~/test.html <<'EOF'
<header><title>This is title</title></header>
Hello world
EOF

kubectl cp ~/test.html "${my_nginx_pod}:/usr/share/nginx/html/test.html"
```

### 4.4 Expose the Pod Externally (`LoadBalancer`) & Test

```bash
kubectl expose pod "$my_nginx_pod" --port 80 --type LoadBalancer
kubectl get services --watch
```

*(Note: Exposing the Pod directly attaches the `LoadBalancer` to that specific Pod's labels; in production, expose the **Deployment** via `kubectl expose deployment nginx-1` so traffic follows replacement Pods automatically.)*

Once `EXTERNAL-IP` appears:
```bash
EXTERNAL_IP="$(kubectl get svc "$my_nginx_pod" -o jsonpath='{.status.loadBalancer.ingress[0].ip}')"
curl "http://${EXTERNAL_IP}/test.html"

kubectl top pods
```

*(In **GUI:** **Workloads → `nginx-1` → Actions → Expose** → Port `80`, Type `Load balancer`.)*

---

## Task 5: Deploy YAML Pod & Introspect Live (`new-nginx`)

> **Important:** Live changes made with `kubectl cp` or `kubectl exec` are **ephemeral**—they disappear if the Pod restarts. Use them only for debugging; in production, bake files into the image or mount a `ConfigMap` (see [`manifests/nginx-configmap-example.yaml`](manifests/nginx-configmap-example.yaml)).

### 5.1 Deploy `new-nginx` from YAML

Either clone the lab repo as instructed (`~/training-data-analyst/courses/ak8s/v1.1/GKE_Shell/`) or apply [`manifests/new-nginx-pod.yaml`](manifests/new-nginx-pod.yaml) directly:

```bash
kubectl apply -f manifests/new-nginx-pod.yaml
kubectl get pods --watch
```

### 5.2 Exec into the Container & Create `test.html`

```bash
kubectl exec -it new-nginx -- /bin/bash
```
Inside the Pod shell:
```bash
apt-get update && apt-get install -y nano
cd /usr/share/nginx/html
cat > test.html <<'EOF'
<header><title>This is title</title></header>
Hello world
EOF
exit
```

### 5.3 Port-Forward & Stream Live Logs (Multi-Terminal Test)

- **Terminal 1 (port-forward):**
  ```bash
  kubectl port-forward new-nginx 10081:80
  ```
- **Terminal 2 (stream logs with timestamps):**
  ```bash
  kubectl logs new-nginx -f --timestamps
  ```
- **Terminal 3 (send HTTP request through tunnel):**
  ```bash
  curl http://127.0.0.1:10081/test.html
  ```

---

## Terraform Equivalent

See [`terraform/`](terraform/README.md) for the declarative Terraform implementation (`google_container_cluster` + `kubernetes_deployment_v1` + `kubernetes_service_v1` + `kubernetes_pod_v1`):

- [`terraform/versions.tf`](terraform/versions.tf)
- [`terraform/variables.tf`](terraform/variables.tf)
- [`terraform/main.tf`](terraform/main.tf)
- [`terraform/outputs.tf`](terraform/outputs.tf)
- [`terraform/terraform.tfvars.example`](terraform/terraform.tfvars.example)

---

## ACE Exam Study Notes

| Command | Purpose |
| :--- | :--- |
| `gcloud container clusters get-credentials <NAME> --region=<REGION>` | Populates `~/.kube/config` and sets `current-context` |
| `kubectl config use-context gke_<PROJECT>_<LOCATION>_<CLUSTER>` | Switches active cluster context |
| `kubectl cp <local> <pod>:<path> [-c <container>]` | Copies files to/from a running container (ephemeral) |
| `kubectl exec -it <pod> -- /bin/bash` | Opens an interactive shell inside a container |
| `kubectl port-forward <pod> <local_port>:<pod_port>` | Tunnels a local port to a Pod without creating a Service |
| `kubectl logs <pod> -f --timestamps` | Streams container stdout/stderr logs in real time |

---

## Optional Cleanup

If created via CLI or Console:
```bash
kubectl delete pod new-nginx
kubectl delete svc "$my_nginx_pod"
kubectl delete deployment nginx-1
gcloud container clusters delete "$my_cluster" --region "$my_region" --quiet
```

If provisioned via Terraform:
```bash
terraform -chdir=terraform destroy
```
