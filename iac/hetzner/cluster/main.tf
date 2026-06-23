# The cluster API has no public endpoint. These providers talk to it through a
# local kubeconfig whose server is 127.0.0.1:6443, which works while an SSH tunnel
# (local 6443 -> cp-0:6443, via the bastion) is open. See the network/cluster
# outputs and README for the exact tunnel command.
provider "kubernetes" {
  config_path = pathexpand(var.kubeconfig_path)
}

provider "helm" {
  kubernetes {
    config_path = pathexpand(var.kubeconfig_path)
  }
}

# Bootstraps Flux into the cluster and commits its manifests to the repo over SSH.
# Talks to the cluster via the same tunnelled kubeconfig as the other providers. The SSH
# key is a repo deploy key registered out of band (see flux.tf / README); no GitHub PAT.
provider "flux" {
  kubernetes = {
    config_path = pathexpand(var.kubeconfig_path)
  }
  git = {
    url = "ssh://git@github.com/${var.github_owner}/${var.github_repository}.git"
    ssh = {
      username    = "git"
      private_key = var.flux_ssh_private_key
    }
  }
}


# Secret-zero: the hcloud API token, consumed by the CCM (and later the CSI driver)
# from the conventional kube-system "hcloud" secret. This token cannot live in Vault
# because Vault depends on the CCM (scheduling) and CSI (storage) it bootstraps.
resource "kubernetes_secret" "hcloud" {
  metadata {
    name      = "hcloud"
    namespace = "kube-system"
  }

  data = {
    token = var.hcloud_token
  }

  type = "Opaque"
}

# hcloud cloud-controller-manager.
#  - Clears the node.cloudprovider.kubernetes.io/uninitialized taint, sets providerIDs
#    and node addresses; this is what unblocks normal pod scheduling.
#  - Tolerates the uninitialized taint itself and uses dnsPolicy: Default (node
#    resolv.conf), so it can resolve api.hetzner.cloud before coredns schedules.
#  - networking.enabled is left OFF on purpose: enabling it adds --allocate-node-cidrs
#    (conflicts with k3s's own node-IPAM), hostNetwork, and a route controller we don't
#    want (flannel already does pod networking). We instead inject HCLOUD_NETWORK so the
#    instances controller is network-aware and reports each private-only node's private
#    IP as its InternalIP. The route controller only starts when both --allocate-node-cidrs
#    and --configure-cloud-routes are true, so leaving the former off keeps it off.
#  - HCLOUD_LOAD_BALANCERS_* set cluster-wide LB defaults so the ingress Service needs no
#    Hetzner-specific annotations. This keeps the provider coupling here (the cloud-glue
#    layer) instead of in the portable gitops/ tree: location matches the nodes, and
#    use-private-ip is required because the nodes are private-only (no public IP for the
#    LB to target). Per-Service annotations still override these if ever needed.
resource "helm_release" "hccm" {
  name       = "hccm"
  namespace  = "kube-system"
  repository = "https://charts.hetzner.cloud"
  chart      = "hcloud-cloud-controller-manager"
  version    = var.ccm_chart_version

  values = [yamlencode({
    networking = {
      enabled = false
    }
    env = {
      HCLOUD_NETWORK = {
        value = var.network_name
      }
      HCLOUD_LOAD_BALANCERS_LOCATION = {
        value = var.location
      }
      HCLOUD_LOAD_BALANCERS_USE_PRIVATE_IP = {
        value = "true"
      }
    }
  })]

  depends_on = [kubernetes_secret.hcloud]
}


# Flux bootstrap: the handoff from Terraform to GitOps. After this, everything in the
# repo's gitops/ tree (platform add-ons + apps) is reconciled by Flux, and changes are
# made by committing to main rather than by Terraform.
#
# Auth model: a repo-scoped SSH deploy key, generated and registered on the repo OUT OF
# BAND (once, by hand or the gh CLI) — not by Terraform. This keeps a GitHub PAT
# (GITHUB_TOKEN) out of the workflow entirely: Terraform never calls the GitHub API, so
# routine applies (and a one-command spin-up) need no token. The private half is supplied
# as a sensitive var (var.flux_ssh_private_key, e.g. TF_VAR_flux_ssh_private_key or a
# terragrunt/secrets-store input); flux_bootstrap_git uses it to push the initial
# flux-system manifests and Flux stores it in-cluster to pull thereafter. The deploy key
# needs WRITE access because bootstrap commits the gotk manifests. See README for setup.
resource "flux_bootstrap_git" "this" {
  path               = var.flux_path
  embedded_manifests = true

  # Depends on the CCM so Flux's own pods can schedule (the uninitialized taint must be
  # cleared first).
  depends_on = [helm_release.hccm]
}
