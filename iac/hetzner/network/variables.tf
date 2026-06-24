variable "lab_hcloud_token" {
  description = "Hetzner Cloud API token. Supply via TF_VAR_lab_hcloud_token. Used only to configure the hcloud provider; provider config is not persisted to Terraform state."
  type        = string
  sensitive   = true
}

variable "project" {
  type    = string
  default = "zing-lab"
}

variable "ssh_keys" {
  description = "Admin SSH public keys for debug access, keyed by short id. Single source of truth for key material; consumed by the hcloud_ssh_key resources."
  type        = map(string)
  default = {
    "ubu-zing" = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQDh9lpxGWT5v+UxkwS46akDpBZTw9ZKfnEnD0B3qAsPmecRjUxvXD4OcpDUEfelMht8VOlPZRblpq6RsUAK9sI/w5fr4S2Egq8e+unGg5EFkopES0nEw8puSqsoyDkub0DurKs8Z3RvfdLuyr905Sh2+wMbkWMuav0dyp2L2BkAqvAh3h297HAGEd8joCe8oMVq93aVXZFcAMq3hV4NzmMaaq7mi2ec02bwYDwvETpBe0N2mzSspRVw7wpWmcVbWiu9YlNevyh/XYofMqbbZnbholI6XymK11MAf/tztNlVIVOjHcXrszXn6/hl9FgTGBPKw5rpcIIxETeQRvcvl9oUuWcKrmvwn36pnm+cNDYnCVXy2op4oFkERnuHmcw/OdhW58owkcofJqoM92tlmyEINZiI5YbH502DLYecB0U8vkPI2S9/gKAL7G56/D4p6lHiBD+SbxiGgzhv6zrNQmvwk9OLffHjuBV2pNfaupGJSp4BfJt9E1j6lCPQSDZVTJs="
    "mac-zing" = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDaZE7uDouHdNUn+Zs2RERiraZTzfGgSNYURrsF7ezMJF28tWIslIPmPq+9locsVO3zIXICW9SD3wzsr2BxtNGhxLa1A8zD/v7xPiNlzsAsrEy8rITgkwIFMZvJzLy2aU3ttnBovqMNetqXyCJNhKsYr89udXxvCj3rfXrW3/vVGKC2DEBf5rS8eYQL7uWurPgV9X+pibK6m1zkUIdiD9DODEHsuH5Teif5d17oRAayvjGYCfPwrmjqZmRhuAOTKNaNxmTaJLu6l8+E7a9LPKuYY4U1EM5/hZvKi8fbz37Og3P2/mRRUmxrN7xMaUGjvBd93ZuO5e0fFUCxnvrnSTLEJPxStv/76wlAIqWQYs/1clHSbu2PhKZIbzmGNm/KI4hy8+L4wxibjW/zX9h7sFpG38HzxzPDEAl1JNGcBnAQMrOf8lUbNZFPiyX5ebdREcBbAJ54ILLbcT6ehmigwnWwBT3a+HPdorKQ4NT1eDS44xNQFc9HmN6n1CdJwXykGFDuZv80GCwmU2Vzh0mFk9pZlXavYntshhGoTx+Sv6vI6QlBMiSH/yvst54Hiu1LdfrirU3iburik5l1xKbhnIjreKUbDKAq20H0HVw9SvfvvsnLFgI2pCOmAOdAUPkiswXvNaRN6j7zXQS1//vxf/tREVOrYGidjH+k6X6yWZAk0Q=="
  }
}

variable "location" {
  type    = string
  default = "nbg1"
}

variable "network_zone" {
  type    = string
  default = "eu-central"
}

variable "network_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "subnet_cidr" {
  type    = string
  default = "10.0.1.0/24"
}

variable "bastion_private_ip" {
  description = "Static private IP of the bastion; also the egress gateway for the 0.0.0.0/0 route."
  type        = string
  default     = "10.0.1.1"
}

variable "bastion_server_type" {
  type    = string
  default = "cx23"
}

variable "bastion_image" {
  type    = string
  default = "ubuntu-24.04"
}

variable "home_ip" {
  description = "Home IP as a CIDR (e.g. 1.2.3.4/32). The only source allowed to SSH the bastion."
  type        = string
}
