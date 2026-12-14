variable "project_id" {
  description = "GCP Project ID for the lab environment"
  type        = string
}

variable "region" {
  description = "GCP region for the VPC subnets, Cloud NAT, and Internal Network Load Balancer"
  type        = string
  default     = "us-west1"
}

variable "zone_1" {
  description = "Zone for pre-provisioned managed instance group instance-group-1 (subnet-a)"
  type        = string
  default     = "us-west1-b"
}

variable "zone_2" {
  description = "Zone for pre-provisioned managed instance group instance-group-2 (subnet-b)"
  type        = string
  default     = "us-west1-c"
}

variable "zone_3" {
  description = "Zone for utility-vm (subnet-a)"
  type        = string
  default     = "us-west1-a"
}

variable "network_name" {
  description = "Existing VPC network name"
  type        = string
  default     = "my-internal-app"
}
