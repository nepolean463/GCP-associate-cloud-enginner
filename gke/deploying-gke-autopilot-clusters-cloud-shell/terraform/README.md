# Terraform Equivalent — Deploying GKE Autopilot Clusters from Cloud Shell

This directory provisions `autopilot-cluster-1`, the `nginx-1` Deployment + `LoadBalancer` Service, and the `new-nginx` Pod declaratively using `hashicorp/google` and `hashicorp/kubernetes` ([Full Lab Guide](../README.md)).

## Usage

```bash
cp terraform.tfvars.example terraform.tfvars   # Set your Project ID and assigned Region
export GOOGLE_OAUTH_ACCESS_TOKEN="$(gcloud auth print-access-token)"

terraform init
terraform plan
terraform apply
```

Fetch `kubeconfig` and run Task 3–5 inspection commands:
```bash
gcloud container clusters get-credentials "$(terraform output -raw cluster_name)" \
  --region="$(terraform output -raw cluster_region)"

kubectl config current-context
kubectl get pods,svc -o wide
```

Clean up:
```bash
terraform destroy
```
