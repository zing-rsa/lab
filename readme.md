# Welcome to my homelab!

This repo contains the infrastructure setup that I use to deploy most of my projects

# Project goals

Create an enterprise grade hosting setup for various apps and services that I want to run

- Compute and application layers are portable to any cloud provider or bare metal
    - Vendor dependencies(RDS, S3, DynamoDb) are acceptable when they are configurable and can be drop-in replaced by alternatives
    - Lock-in to AWS-native/only services (SQS, EKS) is not acceptable
    - At no point should the infra be locked to a provider where an alternative cannot be swapped in place via config
    - NB: The portability goal applies to compute and application layers. The bootstrapping infrastructure (state backend, DNS, initial networking) will always be provider-specific by necessity
- Keep it as simple as possible. Use primitives, nothing fancy, no magic
    - Use basic VMs + k3s for application layer
    - This contributes towards the ease of the portability goal
- Present scaling capabilities
    - Use some form of k8s
    - I should be able to scale the nodes and pods without friction/downtime
- Secure, enterprise grade networking
- There should be an observability stack
    - Grafana LGTM most likely, possibly cloud
    - TODO: Decide self-hosted LGTM on cluster vs Grafana Cloud (tradeoff: portability vs zero-ops)
- There should be an easy to use SDLC (dev>uat>prod)
    - Separate namespaces on k8s 
        - Consider how this differs from a production enterprise setup where there would be a separate AWS account.
    - Versioning via tags
    - Centralized CI/CD pipeline that can be used in application repos
        - Pull request -> CI build image, push tagged to CR
        - Merge to develop -> CD deploy image to dev
        - Manual -> CD promote versioned image to uat, prod
    - TODO: Consider a gitops flow? Argo/Flux?
- A log of all points of maintenance for the infrastructure setup needs to be maintained
    - EC2, k8s, Terraform, etc.
    - Each point where updates will need to be applied over time should be well documented and easy to reference periodically
    - Maintain a MAINTENANCE.md file

# Stack choices

- Repositories               `Github`
- Project management/kanban  `Github`
- Container registry         `Github`
- CI/CD (actions)            `Github`
- Networking                 `AWS`
- DB                         `Postgres (RDS on AWS)`
- Terraform state            `S3+Dynamo (on AWS)`
- Application layer          `VMs + k3s + helm (on AWS)`
- Observability              `Grafana LGTM`
- Secrets management         `Bitwarden Secrets Manager` (TODO: clarify injection mechanism — External Secrets Operator vs Bitwarden k8s operator? How do secrets reach pods?)
- Ingress                    `Nginx`
- Cert management            `cert-manager`
- Backup/DR                  `N/A for now`


# rough approach: 

1. Bootstrap — S3 bucket + DynamoDB table for remote state (manual one-time apply, then migrate)
2. Networking — VPC, subnets, security groups on AWS
3. Compute — EC2 instances + k3s install (user-data or Ansible)
4. Core k8s — Nginx ingress + cert-manager
5. Secrets — Bitwarden operator/ESO (worth resolving the TODO before wiring anything up)
6. Observability — Grafana LGTM stack

# Personal Goals

- Gain a better understanding of k8s
- Learn more about networking
- Sharpen up terraform skills
- Settle on a reproducable infra setup
- Learn more about monitoring and observability
