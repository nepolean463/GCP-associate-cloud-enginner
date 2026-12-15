output "cluster_name" {
  description = "GKE Autopilot cluster name"
  value       = google_container_cluster.autopilot.name
}

output "cluster_region" {
  description = "Region where the GKE Autopilot cluster runs"
  value       = google_container_cluster.autopilot.location
}

output "cluster_endpoint" {
  description = "Kubernetes API server endpoint"
  value       = google_container_cluster.autopilot.endpoint
}

output "deployment_name" {
  description = "Sample nginx Deployment name"
  value       = kubernetes_deployment_v1.nginx_1.metadata[0].name
}
