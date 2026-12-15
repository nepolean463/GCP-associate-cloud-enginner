# -----------------------------------------------------------------------------
# Task 1: Enable Cloud Build & Artifact Registry APIs
# -----------------------------------------------------------------------------

resource "google_project_service" "required_apis" {
  for_each = toset([
    "cloudbuild.googleapis.com",
    "artifactregistry.googleapis.com",
  ])

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

# -----------------------------------------------------------------------------
# Task 2: Artifact Registry Docker Repository
# -----------------------------------------------------------------------------

resource "google_artifact_registry_repository" "docker_repo" {
  project       = var.project_id
  location      = var.region
  repository_id = var.repository_id
  description   = "Docker repository"
  format        = "DOCKER"

  depends_on = [google_project_service.required_apis]
}
