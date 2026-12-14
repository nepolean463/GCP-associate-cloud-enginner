# -----------------------------------------------------------------------------
# Dynamic Discovery: Healthy Zones & Latest Image in Family
# -----------------------------------------------------------------------------

data "google_compute_zones" "region_1" {
  region = var.region_1
  status = "UP"
}

data "google_compute_zones" "region_2" {
  region = var.region_2
  status = "UP"
}

data "google_compute_image" "os" {
  project = var.image_project
  family  = var.image_family
}

# -----------------------------------------------------------------------------
# Custom-Mode VPC Network & Explicit Regional Subnets
# -----------------------------------------------------------------------------

resource "google_compute_network" "mynetwork" {
  name                    = "mynetwork"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "subnet_1" {
  name          = "subnet-${var.region_1}"
  region        = var.region_1
  network       = google_compute_network.mynetwork.id
  ip_cidr_range = "10.10.1.0/24"
}

resource "google_compute_subnetwork" "subnet_2" {
  name          = "subnet-${var.region_2}"
  region        = var.region_2
  network       = google_compute_network.mynetwork.id
  ip_cidr_range = "10.10.2.0/24"
}

# -----------------------------------------------------------------------------
# Least-Privilege Firewall Rules
# -----------------------------------------------------------------------------

resource "google_compute_firewall" "allow_internal_icmp" {
  name          = "mynetwork-allow-internal-icmp"
  network       = google_compute_network.mynetwork.id
  direction     = "INGRESS"
  source_ranges = ["10.10.0.0/16"]

  allow {
    protocol = "icmp"
  }
}

resource "google_compute_firewall" "allow_iap_ssh" {
  name          = "mynetwork-allow-iap-ssh"
  network       = google_compute_network.mynetwork.id
  direction     = "INGRESS"
  source_ranges = var.allowed_ssh_cidrs

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

# -----------------------------------------------------------------------------
# Multi-Region VM Instances via Reusable Child Module
# -----------------------------------------------------------------------------

module "mynet_vm_1" {
  source           = "./modules/vm"
  instance_name    = "mynet-vm-1"
  instance_zone    = data.google_compute_zones.region_1.names[0]
  instance_network = google_compute_network.mynetwork.id
  instance_subnet  = google_compute_subnetwork.subnet_1.id
  image_self_link  = data.google_compute_image.os.self_link
}

module "mynet_vm_2" {
  source           = "./modules/vm"
  instance_name    = "mynet-vm-2"
  instance_zone    = data.google_compute_zones.region_2.names[0]
  instance_network = google_compute_network.mynetwork.id
  instance_subnet  = google_compute_subnetwork.subnet_2.id
  image_self_link  = data.google_compute_image.os.self_link
}
