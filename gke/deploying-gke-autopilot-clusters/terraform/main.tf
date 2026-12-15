# -----------------------------------------------------------------------------
# Enable Kubernetes Engine API
# -----------------------------------------------------------------------------

resource "google_project_service" "container_api" {
  project            = var.project_id
  service            = "container.googleapis.com"
  disable_on_destroy = false
}

# -----------------------------------------------------------------------------
# Task 1: Regional GKE Autopilot Cluster
# -----------------------------------------------------------------------------

resource "google_container_cluster" "autopilot" {
  name                = var.cluster_name
  location            = var.region
  enable_autopilot    = true
  deletion_protection = var.deletion_protection

  depends_on = [google_project_service.container_api]
}

# -----------------------------------------------------------------------------
# Task 2: Sample Workload (nginx-1 Deployment, 3 Replicas)
# -----------------------------------------------------------------------------

resource "kubernetes_deployment_v1" "nginx_1" {
  metadata {
    name      = "nginx-1"
    namespace = "default"
    labels = {
      app = "nginx-1"
    }
  }

  spec {
    replicas = 3

    selector {
      match_labels = {
        app = "nginx-1"
      }
    }

    template {
      metadata {
        labels = {
          app = "nginx-1"
        }
      }

      spec {
        container {
          name  = "nginx"
          image = "nginx:latest"

          port {
            container_port = 80
          }

          resources {
            requests = {
              cpu    = "250m"
              memory = "512Mi"
            }
          }
        }
      }
    }
  }

  depends_on = [google_container_cluster.autopilot]
}
