# Terraform Equivalent — Deploying GKE Autopilot Clusters

This directory provisions the **GKE Autopilot cluster (`autopilot-cluster-1`)** and the **`nginx-1` Deployment (3 replicas)** declaratively using the `hashicorp/google` and `hashicorp/kubernetes` providers ([Full Lab Guide](../README.md)).

## Usage

```bash
cp terraform.tfvars.example terraform.tfvars   # Set your Project ID and assigned region
export GOOGLE_OAUTH_ACCESS_TOKEN="$(gcloud auth print-access-token)"

terraform init
terraform plan
terraform apply
```

> **Note:** Provisioning a GKE Autopilot cluster typically takes 5–12 minutes. Keep `deletion_protection = false` in `terraform.tfvars` for lab/dev clusters so `terraform destroy` can clean up the cluster afterward.

Fetch `kubectl` credentials and inspect the workload:
```bash
gcloud container clusters get-credentials "$(terraform output -raw cluster_name)" \
  --region="$(terraform output -raw cluster_region)"

kubectl get deployments
kubectl get pods -l app=nginx-1 -o wide
```

Clean up:
```bash
terraform destroy
```
