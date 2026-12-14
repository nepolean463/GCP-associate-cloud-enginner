output "vpc_network_name" {
  description = "VPC network created for the lab"
  value       = google_compute_network.my_internal_app.name
}

output "utility_vm_internal_ip" {
  description = "Internal IP address of utility-vm"
  value       = google_compute_instance.utility_vm.network_interface[0].network_ip
}

output "utility_vm_zone" {
  description = "Zone where utility-vm is deployed"
  value       = google_compute_instance.utility_vm.zone
}

output "ilb_vip_address" {
  description = "Reserved static internal VIP for my-ilb"
  value       = google_compute_address.my_ilb_ip.address
}

output "backend_service_id" {
  description = "Resource ID of the Regional Internal Backend Service"
  value       = google_compute_region_backend_service.my_ilb.id
}

output "forwarding_rule_id" {
  description = "Resource ID of the Internal Forwarding Rule"
  value       = google_compute_forwarding_rule.my_ilb_forwarding_rule.id
}

output "nat_router_name" {
  description = "Cloud Router backing Cloud NAT"
  value       = google_compute_router.nat_router.name
}
