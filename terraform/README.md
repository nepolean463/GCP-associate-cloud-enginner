# Terraform Lab Equivalents

This directory contains declarative **Terraform** (`hashicorp/google`) implementations corresponding to the **GUI & `gcloud` CLI** lab guides at the repository root.

| Lab | Terraform Directory | GUI & CLI Guide |
| :--- | :--- | :--- |
| Configure an Internal Network Load Balancer | [`internal-network-load-balancer/`](internal-network-load-balancer/README.md) | [`internal-network-load-balancer-cli-lab.md`](../internal-network-load-balancer-cli-lab.md) |
| Automating Infrastructure Deployment (CBL036 — Lab Exact) | [`automating-infrastructure-terraform-cbl036/`](automating-infrastructure-terraform-cbl036/README.md) | [`automating-infrastructure-terraform-cbl036-cli-lab.md`](../automating-infrastructure-terraform-cbl036-cli-lab.md) |
| Automating Infrastructure Deployment (CBL036 — Production Best Practice) | [`automating-infrastructure-terraform-cbl036-production/`](automating-infrastructure-terraform-cbl036-production/README.md) | [`automating-infrastructure-terraform-cbl036-cli-lab.md`](../automating-infrastructure-terraform-cbl036-cli-lab.md#industry-standards--production-best-practices-zones-images--networking) |
| Working with Cloud Build (CBL139) | [`working-with-cloud-build-cbl139/`](working-with-cloud-build-cbl139/README.md) | [`working-with-cloud-build-cbl139-cli-lab.md`](../working-with-cloud-build-cbl139-cli-lab.md) |
| Deploying GKE Autopilot Clusters | [`../gke/deploying-gke-autopilot-clusters/terraform/`](../gke/deploying-gke-autopilot-clusters/terraform/README.md) | [`../gke/deploying-gke-autopilot-clusters/`](../gke/deploying-gke-autopilot-clusters/README.md) |
| Running a Containerized App on GKE (GSP015) | [`../gke/running-containerized-app-gsp015/terraform/`](../gke/running-containerized-app-gsp015/terraform/README.md) | [`../gke/running-containerized-app-gsp015/`](../gke/running-containerized-app-gsp015/README.md) |
| Deploying GKE Autopilot Clusters from Cloud Shell | [`../gke/deploying-gke-autopilot-clusters-cloud-shell/terraform/`](../gke/deploying-gke-autopilot-clusters-cloud-shell/terraform/README.md) | [`../gke/deploying-gke-autopilot-clusters-cloud-shell/`](../gke/deploying-gke-autopilot-clusters-cloud-shell/README.md) |

## General Workflow

```bash
cd terraform/<lab-directory>
cp terraform.tfvars.example terraform.tfvars   # Set your active Project ID / region / zones
terraform init
terraform plan
terraform apply
```

> **Note:** Never commit `.terraform/`, `terraform.tfstate*`, or `terraform.tfvars` (if it contains environment-specific state/secrets) to GitHub.
