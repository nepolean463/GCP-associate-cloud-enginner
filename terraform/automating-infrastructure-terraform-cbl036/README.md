# Terraform Implementation — CBL036: Automating Infrastructure Deployment

This directory matches the exact file names and Terraform code from **CBL036: Automating the Deployment of Infrastructure Using Terraform** ([MOP & GUI/CLI/Terraform Guide](../../automating-infrastructure-terraform-cbl036-cli-lab.md)).

## Structure (under `/home/nepo/gcp-ace/`)

```text
/home/nepo/gcp-ace/terraform/automating-infrastructure-terraform-cbl036/
├── provider.tf
├── mynetwork.tf
└── instance/
    ├── main.tf
    └── variables.tf
```

## Before Running `terraform apply`

`mynetwork.tf` is configured with `"us-east1-b"` and `"europe-west4-b"` (matching the lab project's auto-mode subnets), and `instance/main.tf` uses `"debian-cloud/debian-12"`. Update those strings if your active Qwiklabs panel assigns different zones or a different Debian image.

## Usage

If running outside Cloud Shell, export your Project ID and access token for `provider "google" {}`:

```bash
export GOOGLE_PROJECT="YOUR_PROJECT_ID"
export GOOGLE_OAUTH_ACCESS_TOKEN="$(gcloud auth print-access-token)"

terraform fmt
terraform init
terraform plan
terraform apply
```

Verify connectivity from `mynet-vm-1` to `mynet-vm-2`:

```bash
VM2_IP="$(gcloud compute instances describe mynet-vm-2 --zone="<ZONE_2>" --format="value(networkInterfaces[0].networkIP)")"
gcloud compute ssh mynet-vm-1 --zone="<ZONE_1>" --command="ping -c 3 ${VM2_IP}"
```

Tear down when finished:

```bash
terraform destroy
```
