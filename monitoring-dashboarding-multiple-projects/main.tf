locals {
  worker_projects = {
    worker_1 = {
      project_id = var.worker_1_project_id
      vm_name    = "worker-1-server"
      stage      = "dev"
    }
    worker_2 = {
      project_id = var.worker_2_project_id
      vm_name    = "worker-2-server"
      stage      = "test"
    }
  }

  monitoring_projects = toset([
    var.monitoring_project_id,
    var.worker_1_project_id,
    var.worker_2_project_id,
  ])
}

# -----------------------------------------------------------------------------
# Enable required APIs across Monitoring Project, Worker 1, and Worker 2
# -----------------------------------------------------------------------------
resource "google_project_service" "monitoring_api" {
  for_each           = local.monitoring_projects
  project            = each.value
  service            = "monitoring.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_service" "compute_api" {
  for_each           = local.worker_projects
  project            = each.value.project_id
  service            = "compute.googleapis.com"
  disable_on_destroy = false
}

# -----------------------------------------------------------------------------
# Task 1 & Task 3: Worker VMs (e2-medium, Nginx on :80, GCE labels) & Firewalls
# -----------------------------------------------------------------------------
resource "google_compute_firewall" "allow_http" {
  for_each = local.worker_projects

  project = each.value.project_id
  name    = "default-allow-http"
  network = "default"

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["http-server"]

  depends_on = [google_project_service.compute_api]
}

resource "google_compute_instance" "worker_vms" {
  for_each = local.worker_projects

  project      = each.value.project_id
  name         = each.value.vm_name
  machine_type = var.machine_type
  zone         = var.zone
  tags         = ["http-server"]

  labels = {
    component = "frontend"
    stage     = each.value.stage
  }

  boot_disk {
    initialize_params {
      image = var.boot_image
      size  = 10
      type  = "pd-balanced"
    }
  }

  network_interface {
    network = "default"
    access_config {}
  }

  metadata_startup_script = <<-EOT
    #!/bin/bash
    set -euo pipefail
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y nginx
    systemctl enable nginx
    systemctl start nginx
  EOT

  depends_on = [google_compute_firewall.allow_http]
}

# -----------------------------------------------------------------------------
# Task 2: Metrics Scope (Link Worker 1 & Worker 2 into Monitoring Project)
# -----------------------------------------------------------------------------
resource "google_monitoring_monitored_project" "workers" {
  for_each = local.worker_projects

  metrics_scope = var.monitoring_project_id
  name          = each.value.project_id

  depends_on = [google_project_service.monitoring_api]
}

# -----------------------------------------------------------------------------
# Task 3: Monitoring Groups (Parent + Subgroup)
# -----------------------------------------------------------------------------
resource "google_monitoring_group" "frontend_servers" {
  project      = var.monitoring_project_id
  display_name = "Frontend Servers"
  filter       = "resource.metadata.user_labels.component=\"frontend\""

  depends_on = [google_monitoring_monitored_project.workers]
}

resource "google_monitoring_group" "frontend_dev" {
  project      = var.monitoring_project_id
  display_name = "Frontend Dev"
  parent_name  = google_monitoring_group.frontend_servers.name
  filter       = "resource.metadata.user_labels.stage=\"dev\""
}

# -----------------------------------------------------------------------------
# Task 4: HTTP Uptime Check & Optional Email Alert Policy
# -----------------------------------------------------------------------------
resource "google_monitoring_uptime_check_config" "frontend_servers_uptime" {
  project      = var.monitoring_project_id
  display_name = "Frontend Servers Uptime"
  timeout      = "10s"
  period       = "60s"

  http_check {
    path           = "/"
    port           = 80
    request_method = "GET"
  }

  resource_group {
    resource_type = "INSTANCE"
    group_id      = google_monitoring_group.frontend_servers.name
  }

  depends_on = [google_compute_instance.worker_vms]
}

resource "google_monitoring_notification_channel" "email" {
  count = var.alert_email != "" ? 1 : 0

  project      = var.monitoring_project_id
  display_name = "Frontend Uptime Email"
  type         = "email"

  labels = {
    email_address = var.alert_email
  }

  depends_on = [google_project_service.monitoring_api]
}

resource "google_monitoring_alert_policy" "uptime_failure" {
  count = var.alert_email != "" ? 1 : 0

  project               = var.monitoring_project_id
  display_name          = "Frontend Servers Uptime Failure"
  combiner              = "OR"
  notification_channels = [google_monitoring_notification_channel.email[0].name]

  conditions {
    display_name = "Uptime check failed"

    condition_threshold {
      filter          = "metric.type=\"monitoring.googleapis.com/uptime_check/check_passed\" AND resource.type=\"gce_instance\" AND metric.label.\"check_id\"=\"${google_monitoring_uptime_check_config.frontend_servers_uptime.uptime_check_id}\""
      comparison      = "COMPARISON_GT"
      threshold_value = 1
      duration        = "60s"

      aggregations {
        alignment_period     = "60s"
        cross_series_reducer = "REDUCE_COUNT_FALSE"
        per_series_aligner   = "ALIGN_NEXT_OLDER"
      }
    }
  }
}

# -----------------------------------------------------------------------------
# Task 5: Custom Dashboard ("Developer's Frontend")
# -----------------------------------------------------------------------------
resource "google_monitoring_dashboard" "developers_frontend" {
  project = var.monitoring_project_id

  dashboard_json = jsonencode({
    displayName = "Developer's Frontend"
    gridLayout = {
      columns = 2
      widgets = [
        {
          title = "Dev Server Uptime"
          xyChart = {
            chartOptions = {
              mode = "COLOR"
            }
            dataSets = [
              {
                minAlignmentPeriod = "300s"
                plotType           = "LINE"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "metric.type=\"monitoring.googleapis.com/uptime_check/check_passed\" resource.type=\"gce_instance\" resource.label.\"instance_id\"=\"${google_compute_instance.worker_vms["worker_1"].instance_id}\""
                    aggregation = {
                      alignmentPeriod  = "300s"
                      perSeriesAligner = "ALIGN_COUNT_TRUE"
                    }
                  }
                }
              }
            ]
            yAxis = {
              scale = "LINEAR"
            }
          }
        },
        {
          title = "Dev Server CPU Utilization"
          xyChart = {
            chartOptions = {
              mode = "COLOR"
            }
            dataSets = [
              {
                minAlignmentPeriod = "60s"
                plotType           = "LINE"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "metric.type=\"compute.googleapis.com/instance/cpu/utilization\" resource.type=\"gce_instance\" metric.label.\"instance_name\"=\"worker-1-server\""
                    aggregation = {
                      alignmentPeriod  = "60s"
                      perSeriesAligner = "ALIGN_MEAN"
                    }
                  }
                }
              }
            ]
            yAxis = {
              scale = "LINEAR"
            }
          }
        }
      ]
    }
  })

  depends_on = [google_monitoring_uptime_check_config.frontend_servers_uptime]
}
