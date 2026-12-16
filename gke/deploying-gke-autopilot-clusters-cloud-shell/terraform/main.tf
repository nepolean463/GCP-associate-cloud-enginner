# -----------------------------------------------------------------------------
# Enable Kubernetes Engine API
# -----------------------------------------------------------------------------

resource "google_project_service" "container_api" {
  project            = var.project_id
  service            = "container.googleapis.com"
  disable_on_destroy = false
}

# -----------------------------------------------------------------------------
# Task 1: Regional GKE Autopilot Cluster (autopilot-cluster-1)
# -----------------------------------------------------------------------------

resource "google_container_cluster" "autopilot" {
  name                = var.cluster_name
  location            = var.region
  enable_autopilot    = true
  deletion_protection = var.deletion_protection

  depends_on = [google_project_service.container_api]
}

# -----------------------------------------------------------------------------
# Task 4: nginx-1 Deployment + LoadBalancer Service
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
    replicas = 1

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
          image = "nginx"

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

resource "kubernetes_service_v1" "nginx_1" {
  metadata {
    name      = "nginx-1"
    namespace = "default"
    labels = {
      app = "nginx-1"
    }
  }

  spec {
    type = "LoadBalancer"

    selector = {
      app = "nginx-1"
    }

    port {
      protocol    = "TCP"
      port        = 80
      target_port = 80
    }
  }

  depends_on = [kubernetes_deployment_v1.nginx_1]
}

# -----------------------------------------------------------------------------
# Task 5: Standalone new-nginx Pod
# -----------------------------------------------------------------------------

resource "kubernetes_pod_v1" "new_nginx" {
  metadata {
    name      = "new-nginx"
    namespace = "default"
    labels = {
      name = "new-nginx"
    }
  }

  spec {
    container {
      name  = "new-nginx"
      image = "nginx"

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

  depends_on = [google_container_cluster.autopilot]
}
