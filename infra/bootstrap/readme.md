# Bootstrap

Creates the S3 bucket and DynamoDB table used as the Terraform remote state backend for all other modules in this repo.

## Why this exists

Terraform needs somewhere to store state before it can manage infrastructure — but creating that storage is itself an infrastructure task. This module breaks the chicken-and-egg problem by running with **local state** (the `terraform.tfstate` file in this directory). It is applied once manually and never again under normal operations.

## What it creates

| Resource | Name | Purpose |
|---|---|---|
| S3 bucket | `zing-lab-tf-state` | Stores `.tfstate` files for all modules |
| DynamoDB table | `zing-lab-tf-locks` | Provides state locking to prevent concurrent applies |

## Usage

```bash
cd infra/bootstrap
terraform init
terraform plan
terraform apply
```

## Local state

The `terraform.tfstate` produced here is gitignored, it can be recovered with a terraform import
