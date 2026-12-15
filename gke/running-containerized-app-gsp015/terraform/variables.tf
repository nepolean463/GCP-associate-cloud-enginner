variable "project_id" {
  description = "GCP Project ID"
  type        = string
}

variable "zone" {
  description = "GCP compute zone for the zonal GKE cluster (hello-world)"
  type        = string
  default     = "us-central1-a"
}

variable "cluster_name" {
  description = "Name of the Standard GKE cluster"
  type        = string
  default     = "hello-world"
}

variable "node_count" {
  description = "Number of nodes in the default zonal pool"
  type        = number
  default     = 3
}

variable "machine_type" {
  description = "Compute Engine machine type for GKE nodes"
  type        = string
  default     = "e2-medium"
}

variable "image" {
  description = "Container image URI (defaults to gcr.io/<project_id>/hello-app:1.0; set ghcr.io/nepolean463/gcp-associate-cloud-enginner/hello-app:1.0 for GHCR)"
  type        = string
  default     = ""
}

variable "image_pull_secret_name" {
  description = "Optional Kubernetes imagePullSecret name (e.g., ghcr-regcred for private GitHub Container Registry packages)"
  type        = string
  default     = ""
}

variable "deletion_protection" {
  description = "Set false for lab/dev clusters so terraform destroy can delete them"
  type        = bool
  default     = false
}
