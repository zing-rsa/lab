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

variable "github_owner" {
  description = "GitHub owner/org of the gitops repo. Also the owner the GITHUB_TOKEN (env) authenticates as."
  type        = string
  default     = "zing-rsa"
}

variable "github_repository" {
  description = "GitHub repo Flux reconciles (this repo). The gitops tree lives at its root under flux_path."
  type        = string
  default     = "lab"
}

variable "flux_path" {
  description = "Path in the repo Flux owns and reconciles. flux-system lands at <flux_path>/flux-system."
  type        = string
  default     = "gitops"
}

variable "cloudflare_api_token" {
  description = "Cloudflare API token (Zone:Read + DNS:Edit, scoped to the zone). Bootstrap secret-zero for external-dns and cert-manager until Vault. Supply via TF_VAR_cloudflare_api_token."
  type        = string
  sensitive   = true
}

variable "cert_manager_namespace" {
  description = "Namespace cert-manager runs in; the cloudflare token secret is created here for it to consume."
  type        = string
  default     = "cert-manager"
}

variable "external_dns_namespace" {
  description = "Namespace external-dns runs in; the cloudflare token secret is created here for it to consume."
  type        = string
  default     = "external-dns"
}

variable "location" {
  description = "Hetzner location (nbg1) for autoscaled nodes (the node group 'region') and the default ingress LB location (HCLOUD_LOAD_BALANCERS_LOCATION on the CCM). Match the compute stack."
  type        = string
  default     = "nbg1"
}

variable "image" {
  description = "Base image for autoscaled nodes. Match the cluster stack."
  type        = string
  default     = "ubuntu-24.04"
}

variable "autoscaler_chart_version" {
  description = "Pinned cluster-autoscaler Helm chart version. Track in MAINTENANCE.md."
  type        = string
  default     = "9.57.0"
}

variable "autoscaler_pool_name" {
  description = "Name of the autoscaler-managed node pool. Servers it creates are labelled with this; static CP/worker nodes are not part of it."
  type        = string
  default     = "autoscaled"
}

variable "autoscaler_min" {
  description = "Minimum nodes in the autoscaled pool. Default 0: the static worker (cluster worker_count) is the baseline, and the autoscaler adds nodes from zero only under scheduling pressure. Raise it to keep extra warm capacity."
  type        = number
  default     = 0
}

variable "autoscaler_max" {
  description = "Maximum nodes in the autoscaled pool."
  type        = number
  default     = 3
}

variable "autoscaler_instance_type" {
  description = "Hetzner server type for autoscaled nodes."
  type        = string
  default     = "cx23"
}

variable "autoscaler_ssh_key" {
  description = "Name of an hcloud SSH key to install on autoscaled nodes for debug access via the bastion."
  type        = string
  default     = "zing-lab-ubu-zing-admin"
}
