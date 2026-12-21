output "worker_1_external_ip" {
  description = "External IP of worker-1-server in Worker 1"
  value       = google_compute_instance.worker_vms["worker_1"].network_interface[0].access_config[0].nat_ip
}

output "worker_2_external_ip" {
  description = "External IP of worker-2-server in Worker 2"
  value       = google_compute_instance.worker_vms["worker_2"].network_interface[0].access_config[0].nat_ip
}

output "frontend_servers_group_name" {
  description = "Resource name of the Frontend Servers Monitoring Group"
  value       = google_monitoring_group.frontend_servers.name
}

output "frontend_dev_subgroup_name" {
  description = "Resource name of the Frontend Dev Monitoring Subgroup"
  value       = google_monitoring_group.frontend_dev.name
}

output "uptime_check_id" {
  description = "Generated Check ID for Frontend Servers Uptime"
  value       = google_monitoring_uptime_check_config.frontend_servers_uptime.uptime_check_id
}

output "dashboard_id" {
  description = "Resource name of the Developer's Frontend custom dashboard"
  value       = google_monitoring_dashboard.developers_frontend.id
}
