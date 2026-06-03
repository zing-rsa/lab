# Networking

Creates the VPC, public subnet, and security group that the k3s nodes run in.

## What it creates

- A 10.0.0.0/16 VPC (zing-lab-vpc) with a single public subnet (10.0.1.0/24 in eu-west-1a) that auto-assigns public IPs. 
- An internet gateway and route table give the subnet internet access by routing 0.0.0.0/0 to the gateway. 
- A security group (zing-lab-nodes) acts as the firewall for the k3s nodes.

## Security group rules

- SSH (22) is allowed from ssh_cidr only. 
- HTTP and HTTPS (80/443) are open to the world. 
- The k3s API (6443) is reachable from within the VPC and from the home IP for kubectl. 
- Nodes can talk to each other freely, and all outbound traffic is allowed.

## Usage

```bash
cd infra/networking
terraform init
terraform plan
terraform apply
```

State is stored in the S3 backend created by bootstrap.

## The ssh_cidr variable

SSH and remote kubectl access are locked to a single IP. Set your current public IP in terraform.tfvars (see terraform.tfvars.example) and re-apply whenever it changes.

## Outputs

vpc_id, public_subnet_id, and nodes_sg_id, consumed by the compute/k3s modules.
