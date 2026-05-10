# Welcome to my homelab!

This repo contains the infrastructure setup that I use to deploy my home projects

# Project goals

Create an pseudo enterprise grade hosting setup for various apps and services that I want to run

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

# Process followed:

1. Create an account on cloud provider(AWS chosen here)
    - create an IAM user and use this going forward
2. Create a bootstrapping terraform project
    - used as the initial bootstrapping setup to create s3+dynamo buckets for shared state.
    - creates iac role (to be assumed by terraform in future)
3. Execute the bootstrapping tf project
    - S3 and Dynamo state setup!
    - iac role created!
4. Start planning networking setup
    - Decide on AZ's
    - Decide on public vs private subnet setups
    - Add Internet and NAT gateways
    - Decide on the access policy to the cluster(bastion, ssh, ssm, vpn, etc)
5. Apply the networking setup
6. Plan compute setup
    - Decide on the instance types
        - serverless? containerised? k8s? k3s?
        - how many nodes?
        - autoscaling policy?
    - How do nodes find each other? 
        - user_data script of each node sets up k3s and connects
7. Deploy compute setup
    - autoscaling group
    - node security groups
    - create server instances
    - create agent instances
    - 

TODO:
  Core k8s — Nginx ingress + cert-manager (helm installs into the cluster)
  Secrets — Bitwarden operator/ESO (worth resolving the TODO from readme first — how do secrets reach pods?)
  Observability — Grafana LGTM (and resolving the self-hosted vs Cloud TODO)

Also worth doing soon, while it's fresh:

- Test the agent join path — bump desired_capacity to 1 in agents.tf, apply, watch a second node appear in kubectl get nodes. Validates
all the SSM + user-data + race-fix work end to end. Drop back to 0 after.
- Commit. A lot has changed since 4574c7b compute wip.
- Start the maintenance log entries you actually use — IP rotation procedure has now been exercised by you doing the initial setup;
worth confirming it matches reality.


# Accepted tradeoffs for this project:
1. Public subnets instead of private subnets + NAT gateway
    - k3s nodes are placed in public subnets.
    - A NAT gateway costs ~$35/month. For a homelab budget this is not justifiable.
    - In a production environment nodes would sit in private subnets. The application load balancer or ingress would be the only internet-facing resource, in a public subnet. Nodes would never have public IPs. NAT gateways (one per AZ for HA) would handle outbound traffic. The cost is justified by the security posture.
2. Single availability zone
    - Homelab — no HA requirement, and cross-AZ data transfer incurs cost
    - Production would span at minimum 2 AZs (ideally 3) so that a single AZ outage does not take down the service. k3s control plane nodes and worker nodes would be distributed across AZs. NAT gateways would be deployed per AZ to avoid cross-AZ traffic costs.
3. Access to instances over SSH: 
    - Direct SSH with IP restriction. Port 22 is restricted to a known home IP in the security group. No bastion host, no SSM.
    - why: AWS SSM (Session Manager) is AWS-specific. It requires IAM instance profiles, the SSM agent, and either a VPC endpoint or internet access to reach the SSM service. This ties the access model to AWS. A bastion host is portable (it is just a VM with SSH), but adds no value when nodes are already in public subnets — a bastion is primarily useful as the single entry point into a private network.
    - Production would use SSM or a dedicated bastion in a hardened subnet, with no SSH exposed at all. All access would be audited and time-limited.