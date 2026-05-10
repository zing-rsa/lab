variable "aws_region" {
  type    = string
  default = "eu-west-1"
}

variable "project" {
  type    = string
  default = "zing-homelab"
}

variable "instance_type" {
  type    = string
  default = "t3.small"
}

variable "max_agent_nodes" {
  type    = number
  default = 3
}

variable "ssh_public_key" {
  type        = string
  description = "Public SSH key for node access."
}
