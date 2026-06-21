# Reads the compute stack's state for values the autoscaler must bake into new nodes:
# the k3s join token, the join endpoint (first control-plane IP), and the k3s version.
# This is the deliberate cross-stack edge: this stack depends on compute (not the reverse).
data "terraform_remote_state" "compute" {
  backend = "s3"
  # Read-only: no lock config needed (reading state does not take a lock).
  config = {
    bucket = "zing-lab-tf-state"
    key    = "hetzner/compute.tfstate"
    region = "eu-west-1"
  }
}
