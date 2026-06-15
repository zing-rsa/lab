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

# Only used at bootstrap to register Flux's SSH deploy key on the repo.
# Reads the API token from the GITHUB_TOKEN environment variable.
provider "github" {
  owner = var.github_owner
}

# Bootstraps Flux into the cluster and commits its manifests to the repo over SSH.
# Talks to the cluster via the same tunnelled kubeconfig as the other providers.
provider "flux" {
  kubernetes = {
    config_path = pathexpand(var.kubeconfig_path)
  }
  git = {
    url = "ssh://git@github.com/${var.github_owner}/${var.github_repository}.git"
    ssh = {
      username    = "git"
      private_key = tls_private_key.flux.private_key_pem
    }
  }
}
