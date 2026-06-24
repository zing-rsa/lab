variable "lab_hcloud_token" {
  description = "Hetzner Cloud API token. Supply via TF_VAR_lab_hcloud_token. Used only to configure the hcloud provider; provider config is not persisted to Terraform state."
  type        = string
  sensitive   = true
}

variable "project" {
  type    = string
  default = "zing-lab"
}

variable "location" {
  type    = string
  default = "nbg1"
}

variable "server_type" {
  type    = string
  default = "cx23"
}

variable "image" {
  type    = string
  default = "ubuntu-24.04"
}

variable "subnet_cidr" {
  description = "Must match the subnet created in the network step; node IPs are derived from it."
  type        = string
  default     = "10.0.1.0/24"
}

variable "k3s_version" {
  description = "Pinned k3s version (INSTALL_K3S_VERSION). Track in MAINTENANCE.md."
  type        = string
  default     = "v1.35.5+k3s1"
}
