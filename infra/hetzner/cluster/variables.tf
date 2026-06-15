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

variable "worker_count" {
  description = "Static (non-autoscaled) baseline workers. The control-plane is tainted unschedulable, so at least one static worker is REQUIRED as the always-on home for cluster-critical pods that don't tolerate the CP taint (CCM, CSI controller, autoscaler, Flux) and for baseline apps. The cluster-autoscaler (infra/hetzner/platform) adds more on top, from zero."
  type        = number
  default     = 1
}

variable "k3s_version" {
  description = "Pinned k3s version (INSTALL_K3S_VERSION). Track in MAINTENANCE.md."
  type        = string
  default     = "v1.35.5+k3s1"
}

variable "ssh_key_names" {
  description = "Names of existing hcloud_ssh_key resources (from the network step) to install on nodes for debug access via the bastion."
  type        = list(string)
  default     = ["zing-lab-ubu-zing-admin", "zing-lab-mac-zing-admin"]
}
