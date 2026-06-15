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
