variable "hcloud_token" {
  description = "Hetzner Cloud API token (secret-zero). Supply via TF_VAR_hcloud_token. Stored encrypted in remote state and written as the kube-system 'hcloud' secret consumed by the CCM (and later the CSI driver)."
  type        = string
  sensitive   = true
}

variable "network_name" {
  description = "Name of the hcloud private network created in the network step. The CCM uses it to report each private-only node's private IP as its InternalIP."
  type        = string
  default     = "zing-lab"
}

variable "kubeconfig_path" {
  description = "Path to a kubeconfig that reaches the cluster API. No public API endpoint exists, so point this at the fetched kubeconfig (server 127.0.0.1:6443) while an SSH tunnel through the bastion is open."
  type        = string
  default     = "~/.kube/zing-lab"
}

variable "ccm_chart_version" {
  description = "Pinned hcloud-cloud-controller-manager Helm chart version (chart == app version). Track in MAINTENANCE.md."
  type        = string
  default     = "1.32.0"
}

variable "csi_chart_version" {
  description = "Pinned hcloud-csi Helm chart version (chart == app version). Track in MAINTENANCE.md."
  type        = string
  default     = "2.21.2"
}
