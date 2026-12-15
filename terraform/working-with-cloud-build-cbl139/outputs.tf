output "repository_url" {
  description = "Docker repository URL for gcloud builds submit / docker push"
  value       = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.docker_repo.repository_id}"
}

output "image_tag_uri" {
  description = "Full Artifact Registry image URI used in CBL139"
  value       = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.docker_repo.repository_id}/quickstart-image:tag1"
}
