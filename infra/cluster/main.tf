terraform {
  required_providers {
    flux = {
      source  = "fluxcd/flux"
      version = "~> 1.4"
    }
  }
}

# Flux is bootstrapped using your local admin kubeconfig (the one fetched per
# MAINTENANCE.md §2). The k3s API is reachable from your home IP, which the
# networking SG already allowlists on 6443 — so no in-cluster credential
# plumbing is needed for the one-time bootstrap.
#
# Bootstrap commits the Flux component manifests into this repo under
# var.flux_path, then configures the in-cluster source to pull from GitHub over
# HTTPS using a personal access token. From that point on Flux runs itself.
provider "flux" {
  kubernetes = {
    config_path    = pathexpand(var.kubeconfig_path)
    config_context = var.kubeconfig_context
  }
  git = {
    url    = "https://github.com/${var.github_owner}/${var.github_repository}.git"
    branch = var.branch
    http = {
      username = "git"
      password = var.github_token
    }
  }
}

resource "flux_bootstrap_git" "this" {
  path = var.flux_path

  # Image automation controllers power the dev auto-deploy / promotion flow.
  components_extra = [
    "image-reflector-controller",
    "image-automation-controller",
  ]
}
