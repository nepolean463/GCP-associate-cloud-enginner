locals {
  backend_startup_script = <<-EOT
    #!/bin/bash
    apt-get update
    apt-get install -y apache2 php wget
    rm -f /var/www/html/index.html
    wget -q -O /var/www/html/index.php https://storage.googleapis.com/cloud-training/gcpnet/ilb/index.php
    systemctl restart apache2
  EOT
}

# -----------------------------------------------------------------------------
# VPC Network & Subnets
# -----------------------------------------------------------------------------

resource "google_compute_network" "my_internal_app" {
  name                    = var.network_name
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "subnet_a" {
  name          = "subnet-a"
  region        = var.region
  network       = google_compute_network.my_internal_app.id
  ip_cidr_range = "10.10.20.0/24"
}

resource "google_compute_subnetwork" "subnet_b" {
  name          = "subnet-b"
  region        = var.region
  network       = google_compute_network.my_internal_app.id
  ip_cidr_range = "10.10.30.0/24"
}

# -----------------------------------------------------------------------------
# Task 1: Base (ICMP / IAP SSH) & Lab Firewall Rules
# -----------------------------------------------------------------------------

resource "google_compute_firewall" "allow_icmp" {
  name          = "app-allow-icmp"
  network       = google_compute_network.my_internal_app.name
  direction     = "INGRESS"
  source_ranges = ["0.0.0.0/0"]

  allow {
    protocol = "icmp"
  }
}

resource "google_compute_firewall" "allow_ssh" {
  name          = "app-allow-ssh"
  network       = google_compute_network.my_internal_app.name
  direction     = "INGRESS"
  source_ranges = ["35.235.240.0/20"]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

resource "google_compute_firewall" "allow_lb_access" {
  name          = "fw-allow-lb-access"
  network       = google_compute_network.my_internal_app.name
  direction     = "INGRESS"
  source_ranges = ["10.10.0.0/16"]
  target_tags   = ["backend-service"]

  allow {
    protocol = "all"
  }
}

resource "google_compute_firewall" "allow_health_checks" {
  name          = "fw-allow-health-checks"
  network       = google_compute_network.my_internal_app.name
  direction     = "INGRESS"
  source_ranges = ["130.211.0.0/22", "35.191.0.0/16"]
  target_tags   = ["backend-service"]

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }
}

# -----------------------------------------------------------------------------
# Task 2: Cloud Router & Cloud NAT for Private Backend VMs
# -----------------------------------------------------------------------------

resource "google_compute_router" "nat_router" {
  name    = "nat-router-${var.region}"
  region  = var.region
  network = google_compute_network.my_internal_app.id
}

resource "google_compute_router_nat" "nat_config" {
  name                               = "nat-config"
  router                             = google_compute_router.nat_router.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}

# -----------------------------------------------------------------------------
# Task 3: Backend Instance Templates, Managed Instance Groups & Utility VM
# -----------------------------------------------------------------------------

resource "google_compute_instance_template" "mig_1_template" {
  name_prefix             = "instance-group-1-template-"
  machine_type            = "e2-medium"
  tags                    = ["backend-service"]
  metadata_startup_script = local.backend_startup_script

  disk {
    source_image = "debian-cloud/debian-12"
    auto_delete  = true
    boot         = true
  }

  network_interface {
    subnetwork = google_compute_subnetwork.subnet_a.id
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_compute_instance_template" "mig_2_template" {
  name_prefix             = "instance-group-2-template-"
  machine_type            = "e2-medium"
  tags                    = ["backend-service"]
  metadata_startup_script = local.backend_startup_script

  disk {
    source_image = "debian-cloud/debian-12"
    auto_delete  = true
    boot         = true
  }

  network_interface {
    subnetwork = google_compute_subnetwork.subnet_b.id
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_compute_instance_group_manager" "mig_1" {
  name               = "instance-group-1"
  base_instance_name = "instance-group-1"
  zone               = var.zone_1
  target_size        = 1

  version {
    instance_template = google_compute_instance_template.mig_1_template.id
  }

  # Ensure Cloud NAT exists before MIG VMs boot so the startup script can install Apache/PHP
  depends_on = [google_compute_router_nat.nat_config]
}

resource "google_compute_instance_group_manager" "mig_2" {
  name               = "instance-group-2"
  base_instance_name = "instance-group-2"
  zone               = var.zone_2
  target_size        = 1

  version {
    instance_template = google_compute_instance_template.mig_2_template.id
  }

  depends_on = [google_compute_router_nat.nat_config]
}

resource "google_compute_instance" "utility_vm" {
  name         = "utility-vm"
  machine_type = "e2-medium"
  zone         = var.zone_3

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.subnet_a.id
    network_ip = "10.10.20.50"
  }
}

# -----------------------------------------------------------------------------
# Task 4: Regional Internal Passthrough Network Load Balancer (my-ilb)
# -----------------------------------------------------------------------------

resource "google_compute_region_health_check" "my_ilb_health_check" {
  name                = "my-ilb-health-check"
  region              = var.region
  check_interval_sec  = 10
  timeout_sec         = 5
  healthy_threshold   = 2
  unhealthy_threshold = 3

  tcp_health_check {
    port = 80
  }
}

resource "google_compute_region_backend_service" "my_ilb" {
  name                  = "my-ilb"
  region                = var.region
  protocol              = "TCP"
  load_balancing_scheme = "INTERNAL"
  health_checks         = [google_compute_region_health_check.my_ilb_health_check.id]

  backend {
    group          = google_compute_instance_group_manager.mig_1.instance_group
    balancing_mode = "CONNECTION"
  }

  backend {
    group          = google_compute_instance_group_manager.mig_2.instance_group
    balancing_mode = "CONNECTION"
  }
}

resource "google_compute_address" "my_ilb_ip" {
  name         = "my-ilb-ip"
  region       = var.region
  subnetwork   = google_compute_subnetwork.subnet_b.id
  address_type = "INTERNAL"
  address      = "10.10.30.5"
}

resource "google_compute_forwarding_rule" "my_ilb_forwarding_rule" {
  name                  = "my-ilb-forwarding-rule"
  region                = var.region
  load_balancing_scheme = "INTERNAL"
  ip_protocol           = "TCP"
  ports                 = ["80"]
  network               = google_compute_network.my_internal_app.id
  subnetwork            = google_compute_subnetwork.subnet_b.id
  ip_address            = google_compute_address.my_ilb_ip.address
  backend_service       = google_compute_region_backend_service.my_ilb.id
}
