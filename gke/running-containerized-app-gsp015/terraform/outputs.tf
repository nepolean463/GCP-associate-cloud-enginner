output "cluster_name" {
  description = "GKE cluster name"
  value       = google_container_cluster.hello_world.name
}

output "cluster_zone" {
  description = "Zone where the GKE cluster runs"
  value       = google_container_cluster.hello_world.location
}

output "service_external_ip" {
  description = "External IP provisioned by the LoadBalancer Service"
  value       = try(kubernetes_service_v1.hello_app.status[0].load_balancer[0].ingress[0].ip, "pending")
}

output "app_url" {
  description = "Public HTTP URL for hello-app"
  value       = "http://${try(kubernetes_service_v1.hello_app.status[0].load_balancer[0].ingress[0].ip, "<pending>")}"
}
