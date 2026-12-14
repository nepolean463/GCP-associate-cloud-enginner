resource "google_compute_instance" "vm_instance" {
  name         = var.instance_name
  zone         = var.instance_zone
  machine_type = var.instance_type

  boot_disk {
    initialize_params {
      image = var.image_self_link
    }
  }

  network_interface {
    network    = var.instance_network
    subnetwork = var.instance_subnet
    # Private-only by default (no access_config); connect via IAP SSH
  }

  # Prevent OS family minor patch updates from forcing replacement of standalone VMs
  lifecycle {
    ignore_changes = [boot_disk[0].initialize_params[0].image]
  }
}
