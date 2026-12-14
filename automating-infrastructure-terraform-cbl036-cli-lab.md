# Automating the Deployment of Infrastructure Using Terraform (CBL036) — GUI, CLI & Terraform Guide

This document provides the complete end-to-end **Terraform**, **Google Cloud Console (GUI)**, and **`gcloud` CLI** Method of Procedure (MOP), architecture diagram, and ACE study notes for **CBL036: Automating the Deployment of Infrastructure Using Terraform**—covering creating an auto-mode VPC (`mynetwork`), configuring an ingress firewall rule (`mynetwork-allow-http-ssh-rdp-icmp`), building a reusable `./instance` Terraform module, deploying two multi-zone VMs (`mynet-vm-1` and `mynet-vm-2`), and verifying internal ICMP connectivity.

---

## Lab Architecture Diagram

![Automating the Deployment of Infrastructure Using Terraform (CBL036)](images/automating-infrastructure-terraform-cbl036-diagram.jpg)

*(Note: The original lab diagram illustrates `mynetwork` in auto-mode with subnets `10.128.0.0/20` and `10.132.0.0/20` and example VMs `mynet-us-vm` / `mynet-eu-vm`; in this lab's steps and Terraform code, the two VMs are named `mynet-vm-1` and `mynet-vm-2` in your assigned zones.)*

### Component & Dependency Flow (Mermaid)

```mermaid
flowchart LR
    TF["Terraform (tfinfra/ + ./instance module)"] -->|terraform apply| VPC

    subgraph VPC["VPC Network: mynetwork (Auto Mode: one subnet per region)"]
        direction TB
        FW["Firewall: mynetwork-allow-http-ssh-rdp-icmp (INGRESS 0.0.0.0/0 -> tcp:22,80,3389 + icmp)"]
        VM1["mynet-vm-1 (Zone 1, e2-micro, Debian, Internal + Ephemeral External IP)"]
        VM2["mynet-vm-2 (Zone 2, e2-micro, Debian, Internal + Ephemeral External IP)"]

        FW --> VM1
        FW --> VM2
        VM1 <-->|"ping -c 3 <mynet-vm-2 internal IP>"| VM2
    end
```

---

## Prerequisites & Environment Setup

Set your lab Project ID and the two zones assigned in your lab instructions before running commands:

```bash
export PROJECT_ID="qwiklabs-gcp-04-74ea0d20f63b"      # Replace with your lab Project ID
export ZONE_1="us-east1-b"                        # Assigned Zone 1
export ZONE_2="europe-west4-b"                    # Assigned Zone 2
export DEBIAN_IMAGE="debian-cloud/debian-12"

gcloud config set project "$PROJECT_ID"
```

### Pre-Flight Checks (Cloud Shell or Local Terminal)

```bash
gcloud auth list
gcloud config list project
```

### Install Terraform (if missing in Cloud Shell)

Cloud Shell does not always persist Terraform across ephemeral resets. Install it via the official HashiCorp apt repository and persist the script in `~/.customize_environment`:

```bash
cat <<'EOF' > ~/.customize_environment
# Set up HashiCorp repository and install Terraform
wget -O - https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(grep -oP '(?<=UBUNTU_CODENAME=).*' /etc/os-release || lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt update && sudo apt install -y terraform
EOF
bash ~/.customize_environment

terraform --version
```

---

## Task 1 & 2: Create `mynetwork`, Firewall Rule, and Two VMs

Below are **all three ways** to build the exact same infrastructure:
1. **Terraform** (primary lab method, using a reusable `./instance` module)
2. **Google Cloud Console (GUI)** equivalent
3. **`gcloud` CLI** equivalent

---

### Method 1: Terraform (`terraform/automating-infrastructure-terraform-cbl036/`)

#### Folder Structure (under `/home/nepo/gcp-ace/`)
```text
/home/nepo/gcp-ace/
├── automating-infrastructure-terraform-cbl036-cli-lab.md
├── images/
│   └── automating-infrastructure-terraform-cbl036-diagram.jpg
└── terraform/
    └── automating-infrastructure-terraform-cbl036/   # (named tfinfra/ in Cloud Shell)
        ├── provider.tf
        ├── mynetwork.tf
        └── instance/
            ├── main.tf
            └── variables.tf
```

#### 1. Open `terraform/automating-infrastructure-terraform-cbl036/` and initialize `provider.tf`

```bash
cd /home/nepo/gcp-ace/terraform/automating-infrastructure-terraform-cbl036
```

`provider.tf`:
```hcl
provider "google" {}
```

Initialize the Google provider plugin:
```bash
terraform init
```

#### 2. Create the reusable VM module (`instance/`)

`instance/variables.tf`:
```hcl
variable "instance_name" {}
variable "instance_zone" {}
variable "instance_type" {
  default = "e2-micro"
}
variable "instance_network" {}
```

`instance/main.tf` *(uses Debian 12 `debian-cloud/debian-12`; adjust if your lab specifies a different Debian version)*:
```hcl
resource "google_compute_instance" "vm_instance" {
  name         = var.instance_name
  zone         = var.instance_zone
  machine_type = var.instance_type

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
    }
  }

  network_interface {
    network = var.instance_network

    access_config {
      // Allocate a one-to-one NAT IP to the instance
    }
  }
}
```

#### 3. Define `mynetwork`, the firewall rule, and both VM modules (`mynetwork.tf`)

Configured for `us-east1-b` and `europe-west4-b` (the two auto-mode subnets provisioned in the lab project; update if your lab panel assigns different zones):

```hcl
// Create the mynetwork network
resource "google_compute_network" "mynetwork" {
  name = "mynetwork"
  // RESOURCE properties go here
  auto_create_subnetworks = "true"
}

// Add a firewall rule to allow HTTP, SSH, RDP and ICMP traffic on mynetwork
resource "google_compute_firewall" "mynetwork-allow-http-ssh-rdp-icmp" {
  name = "mynetwork-allow-http-ssh-rdp-icmp"
  // RESOURCE properties go here
  network = google_compute_network.mynetwork.self_link
  allow {
    protocol = "tcp"
    ports    = ["22", "80", "3389"]
  }
  allow {
    protocol = "icmp"
  }
  source_ranges = ["0.0.0.0/0"]
}

// Create the mynet-vm-1 instance
module "mynet-vm-1" {
  source           = "./instance"
  instance_name    = "mynet-vm-1"
  instance_zone    = "us-east1-b"
  instance_network = google_compute_network.mynetwork.self_link
}

// Create the mynet-vm-2 instance
module "mynet-vm-2" {
  source           = "./instance"
  instance_name    = "mynet-vm-2"
  instance_zone    = "europe-west4-b"
  instance_network = google_compute_network.mynetwork.self_link
}
```

#### 4. Format, Initialize Module, Plan, and Apply

```bash
terraform fmt
terraform init
terraform plan
terraform apply
```

Type `yes` when prompted. Expected summary: `Apply complete! Resources: 4 added, 0 changed, 0 destroyed.` (`mynetwork`, `mynetwork-allow-http-ssh-rdp-icmp`, `mynet-vm-1`, and `mynet-vm-2`).

*(The exact matching files are saved in [`terraform/automating-infrastructure-terraform-cbl036/`](terraform/automating-infrastructure-terraform-cbl036/README.md).)*

---

### Method 2: Google Cloud Console (GUI) Equivalent

1. **Create auto-mode VPC (`mynetwork`):**
   - Go to **Navigation menu → VPC network → VPC networks → Create VPC network**.
   - **Name:** `mynetwork`
   - **Subnet creation mode:** **Automatic** (`auto_create_subnetworks = true`).
   - Click **Create**.
2. **Create firewall rule (`mynetwork-allow-http-ssh-rdp-icmp`):**
   - Go to **VPC network → Firewall → Create firewall rule**.
   - **Name:** `mynetwork-allow-http-ssh-rdp-icmp`
   - **Network:** `mynetwork` | **Direction:** `Ingress` | **Action:** `Allow`
   - **Targets:** `All instances in the network`
   - **Source IPv4 ranges:** `0.0.0.0/0`
   - **Protocols and ports:** `Specified protocols and ports` → check **TCP** (`22,80,3389`) and **Other protocols** (`icmp`).
   - Click **Create**.
3. **Create `mynet-vm-1` and `mynet-vm-2`:**
   - Go to **Compute Engine → VM instances → Create instance**.
   - Create **`mynet-vm-1`** in **`$ZONE_1`**, machine type **`e2-micro`**, OS **Debian GNU/Linux 12 (bookworm)**, **Networking → Network interface:** `mynetwork` (auto-selected regional subnet), **External IPv4 address:** `Ephemeral`.
   - Repeat to create **`mynet-vm-2`** in **`$ZONE_2`** with the same machine type, OS, network (`mynetwork`), and ephemeral external IP.

---

### Method 3: `gcloud` CLI Equivalent

```bash
# 1. Create the auto-mode VPC network
gcloud compute networks create mynetwork \
  --subnet-mode=auto

# 2. Create the ingress firewall rule for SSH, HTTP, RDP, and ICMP
gcloud compute firewall-rules create mynetwork-allow-http-ssh-rdp-icmp \
  --network=mynetwork \
  --direction=INGRESS \
  --action=ALLOW \
  --source-ranges=0.0.0.0/0 \
  --rules=tcp:22,tcp:80,tcp:3389,icmp

# 3. Create mynet-vm-1 in ZONE_1
gcloud compute instances create mynet-vm-1 \
  --zone="$ZONE_1" \
  --machine-type=e2-micro \
  --image-family=debian-12 \
  --image-project=debian-cloud \
  --network=mynetwork

# 4. Create mynet-vm-2 in ZONE_2
gcloud compute instances create mynet-vm-2 \
  --zone="$ZONE_2" \
  --machine-type=e2-micro \
  --image-family=debian-12 \
  --image-project=debian-cloud \
  --network=mynetwork
```

---

## Task 3: Verify Your Deployment

### GUI (Cloud Console)
1. **Verify VPC:** Go to **VPC network → VPC networks** and confirm `mynetwork` exists with one auto-created subnetwork per region.
2. **Verify Firewall:** Go to **VPC network → Firewall**, sort by **Network**, and confirm `mynetwork-allow-http-ssh-rdp-icmp` allows `tcp:22,80,3389` and `icmp` from `0.0.0.0/0`.
3. **Verify VMs & Ping Test:**
   - Go to **Compute Engine → VM instances**, note the **Internal IP** of `mynet-vm-2`.
   - Click **SSH** next to `mynet-vm-1`, then run:
     ```bash
     ping -c 3 <MYNET_VM_2_INTERNAL_IP>
     ```

### CLI (`gcloud`)

```bash
# Inspect VPC, firewall rule, and VM internal/external IPs
gcloud compute networks describe mynetwork --format="table(name,autoCreateSubnetworks)"
gcloud compute firewall-rules list --filter="network=mynetwork"
gcloud compute instances list --format="table(name,zone.basename(),networkInterfaces[0].networkIP,networkInterfaces[0].accessConfigs[0].natIP,status)"

# Fetch mynet-vm-2's internal IP and ping it from mynet-vm-1
VM2_IP="$(gcloud compute instances describe mynet-vm-2 --zone="$ZONE_2" --format="value(networkInterfaces[0].networkIP)")"
gcloud compute ssh mynet-vm-1 --zone="$ZONE_1" --command="ping -c 3 $VM2_IP"
```

**Expected result:** `3 packets transmitted, 3 received, 0% packet loss` over `mynetwork` internal routing (even if `mynet-vm-1` and `mynet-vm-2` are in different regions, because every VPC in GCP is global and routes internally across all its subnets).

---

## ACE Exam Study Notes: GUI vs. `gcloud` CLI vs. Terraform

| Concept | Cloud Console (GUI) | `gcloud` CLI | Terraform (`terraform/automating-infrastructure-terraform-cbl036/`) |
| :--- | :--- | :--- | :--- |
| **Execution Style** | Manual clicks | Imperative (fails if resource already exists) | Declarative & idempotent (`plan` / `apply` / `destroy`) |
| **Dependency Ordering** | Manual order | Script order | Implicit graph via `google_compute_network.mynetwork.self_link` |
| **Reusability** | Re-enter form fields | Copy/loop commands | Reusable **child module** (`source = "./instance"`) |
| **External IP Control** | Interface → Ephemeral vs. None | Default ephemeral vs. `--no-address` | `access_config {}` block present vs. omitted |
| **Auto-Mode Subnets** | Automatic mode | `--subnet-mode=auto` | `auto_create_subnetworks = true` |

---

## Industry Standards & Production Best Practices (Zones, Images & Networking)

The lab files in [`terraform/automating-infrastructure-terraform-cbl036/`](terraform/automating-infrastructure-terraform-cbl036/README.md) are intentionally minimal for Qwiklabs. In production GCP + Terraform codebases, follow these standards (implemented in [`terraform/automating-infrastructure-terraform-cbl036-production/`](terraform/automating-infrastructure-terraform-cbl036-production/README.md)):

### 1. OS Image Names (`data "google_compute_image"`)
- **Use `project` + `family` via a `data` source** rather than hardcoding a dated image name inside a child module:
  ```hcl
  data "google_compute_image" "os" {
    project = var.image_project # e.g., "debian-cloud" or your golden-image project
    family  = var.image_family  # e.g., "debian-12" or "my-app-golden"
  }
  ```
- **Standalone VMs vs. MIGs:**
  - On **long-lived standalone VMs**, an image family resolves to newer OS patch builds over time, which can trigger VM replacement on future `terraform apply` runs. Add `lifecycle { ignore_changes = [boot_disk[0].initialize_params[0].image] }` or pin a specific immutable image name.
  - On **Managed Instance Groups (MIGs)**, bake **golden images** with **Packer** in a central image project and roll updates out through `instance_template` + `create_before_destroy`.

### 2. Regions & Zones (`data "google_compute_zones"`)
- **Never hardcode zones inside reusable modules**—accept `zone` / `region` as variables from environment configs (`dev.tfvars`, `prod.tfvars`).
- **Discover healthy zones dynamically** rather than assuming `-a` or `-b` exists in every region (for example, `us-east1` has `b`, `c`, `d` and no `us-east1-a`):
  ```hcl
  data "google_compute_zones" "available" {
    region = var.region
    status = "UP"
  }

  # Single VM:
  zone = data.google_compute_zones.available.names[0]

  # Multi-zone spread across N VMs:
  zone = data.google_compute_zones.available.names[count.index % length(data.google_compute_zones.available.names)]
  ```
- **Prefer Regional MIGs** (`google_compute_region_instance_group_manager`) over single-zone VMs for high availability.

### 3. Custom-Mode VPCs & Least-Privilege Access
- **Disable auto-mode in production (`auto_create_subnetworks = false`):** Auto-mode subnets share fixed `10.128.0.0/9` ranges across projects, which causes IP collisions during VPC peering or Cloud VPN. Create custom subnets with explicit CIDRs (`subnetwork = ...`).
- **Private-only VMs + IAP SSH:** Omit `access_config {}` when public IPs are not required and restrict SSH firewall rules to Cloud IAP (`35.235.240.0/20`) instead of `0.0.0.0/0`.

---

## Optional Cleanup

If using Terraform:
```bash
terraform destroy
```

If created via Console or `gcloud` CLI:
```bash
gcloud compute instances delete mynet-vm-1 --zone="$ZONE_1" --quiet
gcloud compute instances delete mynet-vm-2 --zone="$ZONE_2" --quiet
gcloud compute firewall-rules delete mynetwork-allow-http-ssh-rdp-icmp --quiet
gcloud compute networks delete mynetwork --quiet
```
