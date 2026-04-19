variable "aws_region" {
  type    = string
  default = "eu-west-1"
}

variable "project" {
  type    = string
  default = "zing-homelab"
}

variable "az" {
  type    = string
  default = "eu-west-1a"
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  type    = string
  default = "10.0.1.0/24"
}

variable "ssh_cidr" {
  type        = string
  description = "Your current public IP in CIDR notation (e.g. 1.2.3.4/32). Update and re-apply when your IP changes."
}
