variable "aws_region" {
  type    = string
  default = "eu-west-1"
}

variable "project" {
  type    = string
  default = "zing-homelab"
}

variable "domain_name" {
  type        = string
  description = "Registered domain to host in Route53 (delegated from the registrar)."
  default     = "zingdev.xyz"
}
