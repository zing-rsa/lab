# Private network created in the network step (iac/hetzner/network).
data "hcloud_network" "main" {
  name = var.project
}

# Network stack state: the admin SSH key ids registered there, installed on nodes for debug access
data "terraform_remote_state" "network" {
  backend = "s3"
  config = {
    bucket = "zing-lab-tf-state"
    key    = "hetzner/network.tfstate"
    region = "eu-west-1"
  }
}
