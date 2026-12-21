variable "monitoring_project_id" {
  description = "Project 1 ID (Scoping Project hosting the centralized Metrics Scope, Groups, Uptime Checks, and Dashboard)"
  type        = string
}

variable "worker_1_project_id" {
  description = "Project 2 ID (Worker 1 hosting worker-1-server)"
  type        = string
}

variable "worker_2_project_id" {
  description = "Project 3 ID (Worker 2 hosting worker-2-server)"
  type        = string
}

variable "region" {
  description = "Default GCP region for Compute Engine VMs"
  type        = string
  default     = "us-east1"
}

variable "zone" {
  description = "Default GCP zone for Compute Engine VMs"
  type        = string
  default     = "us-east1-d"
}

variable "machine_type" {
  description = "Machine type for worker-1-server and worker-2-server"
  type        = string
  default     = "e2-medium"
}

variable "boot_image" {
  description = "Debian 12 boot disk image for worker VMs"
  type        = string
  default     = "debian-cloud/debian-12"
}

variable "alert_email" {
  description = "Optional email address for Uptime Check failure alert notifications (leave empty to skip creating channel & alert policy)"
  type        = string
  default     = ""
}
