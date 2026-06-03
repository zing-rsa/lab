variable "kubeconfig_path" {
  type        = string
  description = "Path to the admin kubeconfig for the cluster (server URL must be the public FQDN, see MAINTENANCE.md §2)."
  default     = "~/.kube/zing-homelab"
}

variable "kubeconfig_context" {
  type        = string
  description = "Context within the kubeconfig to use. k3s default is 'default'."
  default     = "default"
}

variable "github_owner" {
  type        = string
  description = "GitHub user/org that owns the GitOps repo."
}

variable "github_repository" {
  type        = string
  description = "GitHub repo name holding the gitops/ tree (this repo)."
}

variable "github_token" {
  type        = string
  description = "GitHub PAT with repo (contents read/write) scope. Used to commit Flux manifests and to seed the in-cluster sync secret."
  sensitive   = true
}

variable "branch" {
  type    = string
  default = "master"
}

variable "flux_path" {
  type        = string
  description = "Path within the repo where the per-cluster Flux manifests live."
  default     = "gitops/clusters/homelab"
}
