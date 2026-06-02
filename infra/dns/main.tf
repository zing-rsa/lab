terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  assume_role {
    role_arn = "arn:aws:iam::533266955819:role/iac"
  }

  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
    }
  }
}

# Public hosted zone for the registered domain.
#
# The domain is registered at Afrihost. After the first apply, take the four
# name servers from the `name_servers` output and set them as the domain's NS
# records in the Afrihost control panel. AWS then becomes authoritative for
# the whole domain. This is a one-time delegation step (see readme.md).
resource "aws_route53_zone" "primary" {
  name = var.domain_name

  tags = {
    Name = "${var.project}-public"
  }
}
