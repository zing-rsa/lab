# Reads the cluster stack's state for values the autoscaler must bake into new nodes:
# the k3s join token, the join endpoint (first control-plane IP), and the k3s version.
# This is the deliberate cross-stack edge: platform depends on cluster (not the reverse).
data "terraform_remote_state" "cluster" {
  backend = "s3"
  # Read-only: no lock config needed (reading state does not take a lock).
  config = {
    bucket = "zing-lab-tf-state"
    key    = "hetzner/cluster.tfstate"
    region = "eu-west-1"
  }
}
