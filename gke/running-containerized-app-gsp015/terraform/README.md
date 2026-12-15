# Terraform Equivalent — GSP015: Running a Containerized App on GKE

This directory provisions the **Standard GKE cluster (`hello-world`, 3 nodes)**, **`hello-app` Deployment**, and **`hello-app` LoadBalancer Service (`80 → 8080`)** declaratively using `hashicorp/google` and `hashicorp/kubernetes` ([Full Lab Guide](../README.md)).

## Prerequisite: Build & Push `hello-app:1.0`

Terraform deploys the Kubernetes Deployment using `gcr.io/<project_id>/hello-app:1.0`, so build and push the container image first (Tasks 2–3):

```bash
export PROJECT_ID="YOUR_PROJECT_ID"
git clone https://github.com/GoogleCloudPlatform/kubernetes-engine-samples
cd kubernetes-engine-samples/quickstarts/hello-app
docker build -t "gcr.io/${PROJECT_ID}/hello-app:1.0" .
gcloud docker -- push "gcr.io/${PROJECT_ID}/hello-app:1.0"
```

*(Alternatively, set `image = "ghcr.io/nepolean463/gcp-associate-cloud-enginner/hello-app:1.0"` in `terraform.tfvars`—plus `image_pull_secret_name = "ghcr-regcred"` if your GitHub package is private—or test with `"us-docker.pkg.dev/google-samples/containers/gke/hello-app:1.0"`.)*

## Usage

```bash
cp terraform.tfvars.example terraform.tfvars   # Set your Project ID and assigned ZONE
export GOOGLE_OAUTH_ACCESS_TOKEN="$(gcloud auth print-access-token)"

terraform init
terraform plan
terraform apply
```

Check the external URL:
```bash
terraform output app_url
curl "$(terraform output -raw app_url)"
```

Clean up:
```bash
terraform destroy
```
