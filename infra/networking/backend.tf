terraform {
  backend "s3" {
    bucket         = "zing-lab-tf-state"
    key            = "networking/terraform.tfstate"
    region         = "eu-west-1"
    dynamodb_table = "zing-lab-tf-locks"
    encrypt        = true

    assume_role = {
      role_arn = "arn:aws:iam::533266955819:role/iac"
    }
  }
}
