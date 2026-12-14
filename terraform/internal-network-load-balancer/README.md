# Terraform Equivalent — Configure an Internal Network Load Balancer

This directory provides a **fully self-contained, declarative Terraform** implementation for the **Configure an Internal Network Load Balancer** lab ([MOP & GUI/CLI Guide](../../internal-network-load-balancer-cli-lab.md)).

## Files

| File | Purpose |
| :--- | :--- |
| `versions.tf` | Terraform & `hashicorp/google` provider constraints |
| `variables.tf` | Input variables (`project_id`, `region`, `zone_1`, `zone_2`, `zone_3`, `network_name`) |
| `main.tf` | Complete stack: VPC, subnets, firewall rules, Cloud Router/NAT, instance templates, MIGs, `utility-vm`, health check, backend service, static IP, and internal forwarding rule |
| `outputs.tf` | Key resource IDs, zone, and IPs (`utility_vm_internal_ip`, `ilb_vip_address`, etc.) |
| `terraform.tfvars.example` | Example lab variable values |

## Usage (Full End-to-End Provisioning)

> **Note:** Because `main.tf` creates the entire stack (`my-internal-app`, `subnet-a`, `subnet-b`, `instance-group-1`, `instance-group-2`, Cloud NAT, `utility-vm`, and `my-ilb`), run this in a clean project (or after tearing down existing lab resources). Cloud NAT is created *before* the MIGs via `depends_on`, so backend instances install Apache/PHP on first boot automatically.

1. Copy the example variables file (if not already present) and set your Project ID and zones:
   ```bash
   cp terraform.tfvars.example terraform.tfvars
   ```
2. Authenticate Terraform with your active `gcloud` credentials:
   ```bash
   export GOOGLE_OAUTH_ACCESS_TOKEN="$(gcloud auth print-access-token)"
   ```
3. Initialize, preview, and apply:
   ```bash
   terraform init
   terraform plan
   terraform apply
   ```
4. Wait ~1–2 minutes for the MIG startup scripts to finish installing Apache/PHP and for health checks to turn `HEALTHY`, then verify:
   ```bash
   gcloud compute backend-services get-health my-ilb --region="$(terraform output -raw nat_router_name | sed 's/nat-router-//')"

   gcloud compute ssh utility-vm --zone="$(terraform output -raw utility_vm_zone)" \
     --tunnel-through-iap --quiet \
     --command="for i in \$(seq 1 10); do curl -s 10.10.30.5; echo; done"
   ```
5. Tear down everything cleanly when finished:
   ```bash
   terraform destroy
   ```
