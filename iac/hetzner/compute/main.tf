provider "hcloud" {
  token = var.lab_hcloud_token
}

#region LOCALS
locals {
  control_plane_count = 3

  # Static private IPs derived from the subnet: CPs at .10+
  control_plane_ips = [for i in range(local.control_plane_count) : cidrhost(var.subnet_cidr, 10 + i)]

  # First control-plane is the cluster-init node and the join/registration endpoint. TODO: fix this snowflake
  first_cp_ip = local.control_plane_ips[0]

  ssh_key_ids = data.terraform_remote_state.network.outputs.ssh_key_ids
}
#endregion

#region CONTROL PLANE NODES
resource "random_password" "k3s_token" {
  # Shared k3s join token. Stored (encrypted) in remote state; embedded in node user_data.
  length  = 48
  special = false
}

resource "hcloud_server" "control_plane" {
  count       = local.control_plane_count
  name        = "${var.project}-cp-${count.index}"
  server_type = var.server_type
  image       = var.image
  location    = var.location
  ssh_keys    = local.ssh_key_ids

  user_data = templatefile("${path.module}/cloud-init/server.yaml.tftpl", {
    k3s_version = var.k3s_version
    token       = random_password.k3s_token.result
    node_ip     = local.control_plane_ips[count.index]
    first_cp_ip = local.first_cp_ip
    is_init     = count.index == 0
  })

  # Private-only: no public IPs. Egress is via the network's 0.0.0.0/0 -> bastion route.
  public_net {
    ipv4_enabled = false
    ipv6_enabled = false
  }

  network {
    network_id = data.hcloud_network.main.id
    ip         = local.control_plane_ips[count.index]
  }

  labels = {
    project = var.project
    role    = "control-plane"
  }

  # user_data only takes effect at first boot, but changing it forces replacement.
  # Ignore it so a cloud-init edit doesn't destroy nodes. Roll cloud-init changes intentionally, one node at a
  # time, with `terraform apply -replace=hcloud_server.control_plane[N]`.
  lifecycle {
    ignore_changes = [user_data]
  }
}

#endregion
