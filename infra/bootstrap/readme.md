# Bootstrap

Creates the S3 bucket and DynamoDB table used as the Terraform remote state backend for all other modules in this repo.

## Why this exists

Terraform needs somewhere to store state before it can manage infrastructure — but creating that storage is itself an infrastructure task. This module breaks the chicken-and-egg problem by running with **local state** (the `terraform.tfstate` file in this directory). It is applied once manually and never again under normal operations.

## What it creates

| Resource | Name | Purpose |
|---|---|---|
| S3 bucket | `zing-homelab-tf-state` | Stores `.tfstate` files for all modules |
| DynamoDB table | `zing-homelab-tf-locks` | Provides state locking to prevent concurrent applies |

Both resources have `prevent_destroy = true`. To delete them you must first remove that lifecycle rule — this is intentional.

## Usage

```bash
cd infra/bootstrap
terraform init
terraform plan
terraform apply
```

Run this **once**, when setting up the repo from scratch. All other modules reference these resources in their `backend.tf` and do not need this module to be re-applied.

## Local state

The `terraform.tfstate` produced here is gitignored. Keep a manual backup of it (e.g. in a password manager or secure note) — if it is lost and the resources still exist in AWS, you can recover by running `terraform import` on the S3 bucket and DynamoDB table.
