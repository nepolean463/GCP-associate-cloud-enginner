variable "project_id" {
  description = "GCP Project ID"
  type        = string
}

variable "region_1" {
  description = "Primary region for subnet-1 and mynet-vm-1"
  type        = string
  default     = "us-east1"
}

variable "region_2" {
  description = "Secondary region for subnet-2 and mynet-vm-2"
  type        = string
  default     = "europe-west4"
}

variable "image_project" {
  description = "Project hosting the OS image (public family or central golden-image project)"
  type        = string
  default     = "debian-cloud"
}

variable "image_family" {
  description = "Image family name resolved dynamically via google_compute_image"
  type        = string
  default     = "debian-12"
}

variable "allowed_ssh_cidrs" {
  description = "Source CIDRs allowed for SSH (defaults to Cloud IAP range)"
  type        = list(string)
  default     = ["35.235.240.0/20"]
}
