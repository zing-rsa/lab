variable "hcloud_token" {
  description = "Hetzner Cloud API token (secret-zero). Supply via TF_VAR_hcloud_token. Stored encrypted in remote state and written as the kube-system 'hcloud' secret consumed by the CCM, and by the gitops-managed CSI driver (referenced by name)."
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

variable "github_owner" {
  description = "GitHub owner/org of the gitops repo. Used to build the SSH clone URL for the flux provider (ssh://git@github.com/<owner>/<repo>.git). No GitHub API auth is used."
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

variable "flux_ssh_private_key" {
  description = "PEM private key whose public half is registered on the repo as a WRITE deploy key (out of band). Supply via TF_VAR_flux_ssh_private_key, e.g. export TF_VAR_flux_ssh_private_key=\"$(cat ~/.ssh/flux-lab-deploy)\". Generate with ssh-keygen and register the public half once (see README)."
  type        = string
  sensitive   = true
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
  description = "Hetzner location (nbg1) for the default ingress LB (HCLOUD_LOAD_BALANCERS_LOCATION on the CCM). Match the compute stack."
  type        = string
  default     = "nbg1"
}
