variable "project_id" {
  description = "GCP Project ID"
  type        = string
}

variable "region" {
  description = "GCP region for the GKE Autopilot cluster"
  type        = string
  default     = "us-central1"
}

variable "cluster_name" {
  description = "Name of the GKE Autopilot cluster"
  type        = string
  default     = "autopilot-cluster-1"
}

variable "deletion_protection" {
  description = "Set false for lab/dev clusters so terraform destroy can delete them"
  type        = bool
  default     = false
}
