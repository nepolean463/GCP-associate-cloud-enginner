variable "project_id" {
  description = "GCP Project ID"
  type        = string
}

variable "region" {
  description = "Artifact Registry repository region (matches your lab REGION)"
  type        = string
  default     = "us-east1"
}

variable "repository_id" {
  description = "Artifact Registry Docker repository ID"
  type        = string
  default     = "quickstart-docker-repo"
}
