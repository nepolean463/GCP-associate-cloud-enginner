output "internal_ip" {
  description = "Internal IP address of the VM"
  value       = google_compute_instance.vm_instance.network_interface[0].network_ip
}

output "zone" {
  description = "Zone where the VM is running"
  value       = google_compute_instance.vm_instance.zone
}
