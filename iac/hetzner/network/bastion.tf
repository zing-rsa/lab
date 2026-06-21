resource "hcloud_ssh_key" "ubu-zing" {
  name       = "${var.project}-ubu-zing-admin"
  public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQDh9lpxGWT5v+UxkwS46akDpBZTw9ZKfnEnD0B3qAsPmecRjUxvXD4OcpDUEfelMht8VOlPZRblpq6RsUAK9sI/w5fr4S2Egq8e+unGg5EFkopES0nEw8puSqsoyDkub0DurKs8Z3RvfdLuyr905Sh2+wMbkWMuav0dyp2L2BkAqvAh3h297HAGEd8joCe8oMVq93aVXZFcAMq3hV4NzmMaaq7mi2ec02bwYDwvETpBe0N2mzSspRVw7wpWmcVbWiu9YlNevyh/XYofMqbbZnbholI6XymK11MAf/tztNlVIVOjHcXrszXn6/hl9FgTGBPKw5rpcIIxETeQRvcvl9oUuWcKrmvwn36pnm+cNDYnCVXy2op4oFkERnuHmcw/OdhW58owkcofJqoM92tlmyEINZiI5YbH502DLYecB0U8vkPI2S9/gKAL7G56/D4p6lHiBD+SbxiGgzhv6zrNQmvwk9OLffHjuBV2pNfaupGJSp4BfJt9E1j6lCPQSDZVTJs="
}

resource "hcloud_ssh_key" "mac-zing" {
  name       = "${var.project}-mac-zing-admin"
  public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDaZE7uDouHdNUn+Zs2RERiraZTzfGgSNYURrsF7ezMJF28tWIslIPmPq+9locsVO3zIXICW9SD3wzsr2BxtNGhxLa1A8zD/v7xPiNlzsAsrEy8rITgkwIFMZvJzLy2aU3ttnBovqMNetqXyCJNhKsYr89udXxvCj3rfXrW3/vVGKC2DEBf5rS8eYQL7uWurPgV9X+pibK6m1zkUIdiD9DODEHsuH5Teif5d17oRAayvjGYCfPwrmjqZmRhuAOTKNaNxmTaJLu6l8+E7a9LPKuYY4U1EM5/hZvKi8fbz37Og3P2/mRRUmxrN7xMaUGjvBd93ZuO5e0fFUCxnvrnSTLEJPxStv/76wlAIqWQYs/1clHSbu2PhKZIbzmGNm/KI4hy8+L4wxibjW/zX9h7sFpG38HzxzPDEAl1JNGcBnAQMrOf8lUbNZFPiyX5ebdREcBbAJ54ILLbcT6ehmigwnWwBT3a+HPdorKQ4NT1eDS44xNQFc9HmN6n1CdJwXykGFDuZv80GCwmU2Vzh0mFk9pZlXavYntshhGoTx+Sv6vI6QlBMiSH/yvst54Hiu1LdfrirU3iburik5l1xKbhnIjreKUbDKAq20H0HVw9SvfvvsnLFgI2pCOmAOdAUPkiswXvNaRN6j7zXQS1//vxf/tREVOrYGidjH+k6X6yWZAk0Q=="
}

# Hetzner Cloud Firewalls only govern public traffic. Private network traffic
# (nodes -> bastion) is unaffected, so the nodes still reach the NAT gateway.
resource "hcloud_firewall" "bastion" {
  name = "${var.project}-bastion"

  rule {
    direction  = "in"
    protocol   = "tcp"
    port       = "22"
    source_ips = [var.home_ip]
  }

  rule {
    direction  = "in"
    protocol   = "icmp"
    source_ips = [var.home_ip]
  }

  labels = {
    project = var.project
  }
}

resource "hcloud_server" "bastion" {
  name        = "${var.project}-bastion"
  server_type = var.bastion_server_type
  image       = var.bastion_image
  location    = var.location

  ssh_keys = [
    hcloud_ssh_key.mac-zing.id,
    hcloud_ssh_key.ubu-zing.id
  ]
  firewall_ids = [hcloud_firewall.bastion.id]
  user_data    = file("${path.module}/cloud-init/bastion.yaml")

  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
  }

  network {
    network_id = hcloud_network.main.id
    ip         = var.bastion_private_ip
  }

  labels = {
    project = var.project
    role    = "bastion"
  }

  # The private NIC must exist before cloud-init configures NAT on it.
  depends_on = [hcloud_network_subnet.main]
}
