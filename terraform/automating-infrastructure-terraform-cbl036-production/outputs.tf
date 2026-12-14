output "resolved_image_self_link" {
  description = "Image resolved from image_project and image_family"
  value       = data.google_compute_image.os.self_link
}

output "mynet_vm_1_zone" {
  description = "Dynamically selected zone for mynet-vm-1"
  value       = module.mynet_vm_1.zone
}

output "mynet_vm_1_internal_ip" {
  description = "Internal IP of mynet-vm-1"
  value       = module.mynet_vm_1.internal_ip
}

output "mynet_vm_2_zone" {
  description = "Dynamically selected zone for mynet-vm-2"
  value       = module.mynet_vm_2.zone
}

output "mynet_vm_2_internal_ip" {
  description = "Internal IP of mynet-vm-2"
  value       = module.mynet_vm_2.internal_ip
}
