terraform {
  required_version = ">= 1.9"

  required_providers {
    hcloud = {
      source  = "hetznercloud/hcloud"
      version = "~> 1.65"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  backend "s3" {
    bucket         = "zing-lab-tf-state"
    key            = "hetzner/compute.tfstate"
    region         = "eu-west-1"
    dynamodb_table = "zing-lab-tf-locks"
    encrypt        = true
  }
}
