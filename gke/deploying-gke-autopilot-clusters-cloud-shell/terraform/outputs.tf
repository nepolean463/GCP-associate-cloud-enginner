output "cluster_name" {
  description = "GKE Autopilot cluster name"
  value       = google_container_cluster.autopilot.name
}

output "cluster_region" {
  description = "Region where the GKE Autopilot cluster runs"
  value       = google_container_cluster.autopilot.location
}

output "kube_context" {
  description = "Expected kubectl context name after running get-credentials"
  value       = "gke_${var.project_id}_${var.region}_${google_container_cluster.autopilot.name}"
}

output "nginx_1_external_ip" {
  description = "External IP assigned to nginx-1 LoadBalancer Service"
  value       = try(kubernetes_service_v1.nginx_1.status[0].load_balancer[0].ingress[0].ip, "pending")
}
