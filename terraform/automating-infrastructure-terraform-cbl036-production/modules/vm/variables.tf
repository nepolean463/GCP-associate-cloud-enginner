variable "instance_name" {
  description = "Name of the Compute Engine VM"
  type        = string
}

variable "instance_zone" {
  description = "Zone resolved dynamically by caller"
  type        = string
}

variable "instance_type" {
  description = "Machine type for the VM"
  type        = string
  default     = "e2-micro"
}

variable "instance_network" {
  description = "VPC network ID"
  type        = string
}

variable "instance_subnet" {
  description = "Explicit regional subnetwork ID"
  type        = string
}

variable "image_self_link" {
  description = "Resolved OS image self_link from google_compute_image"
  type        = string
}
