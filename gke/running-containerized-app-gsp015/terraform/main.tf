locals {
  app_image = var.image != "" ? var.image : "gcr.io/${var.project_id}/hello-app:1.0"
}

# -----------------------------------------------------------------------------
# Enable Required APIs
# -----------------------------------------------------------------------------

resource "google_project_service" "required_apis" {
  for_each = toset([
    "compute.googleapis.com",
    "container.googleapis.com",
    "artifactregistry.googleapis.com",
  ])

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

# -----------------------------------------------------------------------------
# Task 1: Zonal Standard GKE Cluster (hello-world, 3 nodes)
# -----------------------------------------------------------------------------

resource "google_container_cluster" "hello_world" {
  name                = var.cluster_name
  location            = var.zone
  initial_node_count  = var.node_count
  deletion_protection = var.deletion_protection

  node_config {
    machine_type = var.machine_type
    oauth_scopes = [
      "https://www.googleapis.com/auth/cloud-platform",
    ]
  }

  depends_on = [google_project_service.required_apis]
}

# -----------------------------------------------------------------------------
# Task 4: hello-app Deployment & LoadBalancer Service (80 -> 8080)
# -----------------------------------------------------------------------------

resource "kubernetes_deployment_v1" "hello_app" {
  metadata {
    name      = "hello-app"
    namespace = "default"
    labels = {
      app = "hello-app"
    }
  }

  spec {
    replicas = 1

    selector {
      match_labels = {
        app = "hello-app"
      }
    }

    template {
      metadata {
        labels = {
          app = "hello-app"
        }
      }

      spec {
        dynamic "image_pull_secrets" {
          for_each = var.image_pull_secret_name != "" ? [var.image_pull_secret_name] : []
          content {
            name = image_pull_secrets.value
          }
        }

        container {
          name  = "hello-app"
          image = local.app_image

          port {
            container_port = 8080
          }
        }
      }
    }
  }

  depends_on = [google_container_cluster.hello_world]
}

resource "kubernetes_service_v1" "hello_app" {
  metadata {
    name      = "hello-app"
    namespace = "default"
    labels = {
      app = "hello-app"
    }
  }

  spec {
    type = "LoadBalancer"

    selector = {
      app = "hello-app"
    }

    port {
      protocol    = "TCP"
      port        = 80
      target_port = 8080
    }
  }

  depends_on = [kubernetes_deployment_v1.hello_app]
}
