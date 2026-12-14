# Production Best-Practice Variant — CBL036 (Multi-Region VPC & VMs)

This directory is the **industry-standard production refactoring** of [CBL036](../automating-infrastructure-terraform-cbl036/README.md) (documented in [automating-infrastructure-terraform-cbl036-cli-lab.md](../../automating-infrastructure-terraform-cbl036-cli-lab.md)).

## Key Improvements Over the Basic Lab Version

1. **Dynamic Zone Discovery (`data "google_compute_zones"`):** Picks healthy (`status = "UP"`) zones in `var.region_1` and `var.region_2` instead of hardcoding `-a` / `-b` suffixes (which fail in regions like `us-east1` that have no `us-east1-a`).
2. **Dynamic Image Resolution (`data "google_compute_image"`):** Looks up `var.image_project` + `var.image_family` (`debian-cloud` / `debian-12` or a Packer golden-image family), with `lifecycle { ignore_changes = [boot_disk[0].initialize_params[0].image] }` so minor OS patch releases don't force replacement of standalone VMs.
3. **Custom-Mode VPC + Explicit Subnets (`auto_create_subnetworks = false`):** Prevents CIDR overlap across environments and attaches VMs to explicit regional subnets (`10.10.1.0/24`, `10.10.2.0/24`).
4. **Private-Only VMs + Least-Privilege Firewalls:** Omits `access_config` (no public IP exposure) and scopes SSH to Cloud IAP (`35.235.240.0/20`) and ICMP to internal VPC CIDRs (`10.10.0.0/16`).

## Usage

```bash
cp terraform.tfvars.example terraform.tfvars   # Set your Project ID & regions
export GOOGLE_OAUTH_ACCESS_TOKEN="$(gcloud auth print-access-token)"

terraform init
terraform plan
terraform apply
```

Verify IAP SSH + internal ping:
```bash
VM1_ZONE="$(terraform output -raw mynet_vm_1_zone)"
VM2_IP="$(terraform output -raw mynet_vm_2_internal_ip)"
gcloud compute ssh mynet-vm-1 --zone="$VM1_ZONE" --tunnel-through-iap --command="ping -c 3 $VM2_IP"
```

Clean up:
```bash
terraform destroy
```
