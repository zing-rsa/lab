# Usage:

### Note: IP Prerequisite:
- SSH on nodes is locked down to an IP address that is set in `/networking/terraform.tfvars`
- To ssh into nodes, put your current IP address:
```
ssh_cidr = "<your ip>/32"
```

# 1. Jump to folder
`cd ./networking`

# 2. Init/Plan/Apply
`terraform init/plan/apply`