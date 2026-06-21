variable "project" {
  type    = string
  default = "zing-lab"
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
