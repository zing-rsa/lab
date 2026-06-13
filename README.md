# Infra and gitops lab

Infra and gitops setup I use for my personal deployments

# Goals of the project

Create an pseudo enterprise grade hosting setup for various apps and services that I want to run

- Application layer is portable to any cloud provider or bare metal
    - Vendor dependencies(RDS, S3, DynamoDb) are acceptable when they are configurable and can be drop-in replaced by alternatives
    - Lock-in to AWS-native/only services (SQS, EKS) is not acceptable for application layer
    - At no point should the infra be locked to a provider where an alternative cannot be swapped in place via config - this may not be realistic for anything outside app layer
    - NB: The portability goal applies to compute and application layers. The bootstrapping infrastructure (state backend, DNS, initial networking) will always be provider-specific by necessity
- Keep it as simple as possible. Use primitives, nothing fancy, no magic
    - Use basic VMs + k3s for application layer
    - This contributes towards the ease of the portability goal
- Present scaling capabilities
    - Use some form of k8s - k3s
    - I should be able to scale the nodes and pods without friction/downtime
- Secure, enterprise grade* networking
- There should be an observability stack
    - Grafana LGTM most likely, self hosted
- There should be an easy to use SDLC (dev>uat>prod)
    - Separate namespaces on k8s
        - Consider how this differs from a production enterprise setup where there would be a separate AWS account.
    - Versioning via tags
    - Centralized CI/CD pipeline that can be used in application repos
        - Pull request -> CI build image, push tagged to CR
        - Merge to develop -> CD deploy image to dev
        - Manual -> CD promote versioned image to uat, prod
    - GitOps: hybrid model. Terraform (`infra/cluster`) bootstraps Flux; Flux then
      reconciles the `gitops/` tree (platform + apps). Promotion dev>uat>prod is a
      Git change. See `gitops/README.md`.
- A log of all points of maintenance for the infrastructure setup needs to be maintained
    - EC2, k8s, Terraform, etc.
    - Each point where updates will need to be applied over time should be well documented and easy to reference periodically
    - Maintain a MAINTENANCE.md file


# Personal Goals

- Gain a better understanding of k8s
- Learn more about networking
- Sharpen up terraform skills
- Settle on a reproducable infra setup
- Learn more about monitoring and observability

# Stack choices

- Repositories               `Github`
- Project management/kanban  `Github`
- Container registry         `Github`
- CI/CD (actions)            `Github`
- GitOps / CD                `Flux (bootstrapped by Terraform)`
- Networking                 `AWS`
- DB                         `Postgres (RDS on AWS)`
- Terraform state            `S3+Dynamo (on AWS)`
- Application layer          `VMs + k3s + helm (on AWS)`
- Observability              `Self hosted Grafana LGTM`
- Secrets management         `Vault + Vault Operator`
- Ingress                    `Gateway API (Envoy Gateway)` - replaced Nginx after its decommissioning
- Cert management            `cert-manager`
- Backup/DR                  `N/A for now`


# rough approach: 

1. Bootstrap — S3 bucket + DynamoDB table for remote state (manual one-time apply, then migrate)
2. Networking — VPC, subnets, security groups on AWS
3. Compute — EC2 instances + k3s install (user-data or Ansible)
4. Core k8s — Gateway API ingress + cert-manager
5. Secrets — Vault
6. Observability — Grafana LGTM stack
7. DB
8. CI/CD
9. Hello world?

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
8. Create route53 zone to manage DNS (/dns)
    - apply /dns
9. Delegate control of domain from registrar to route53(to allow subdomain registration)
    - update nameservers with nameservers retrieved from /dns apply
10. Update compute server tls-san with a domain for k8s
11. Bootstrap Flux onto the cluster (/cluster) — Terraform installs Flux, points it at gitops/
    - apply /cluster
12. GitOps takes over: Flux reconciles the gitops/ tree
13. Setup: Core k8s — Gateway API (Envoy Gateway) + cert-manager  [scaffolded]
14. external-dns — auto-manage Route53 records for HTTPRoute hostnames
15. HTTPS — cert-manager-issued certs on the Gateway TLS listener
    - hello.zingdev.xyz is up!


TODO (now delivered via the gitops/ tree, reconciled by Flux):
  Finish Cluster autoscaling. CA is running in cluster but it doesn't scale the nodes
  Secrets — Vault + Vault Secrets Operator (self-hosted on cluster)
  Observability — self-hosted Grafana LGTM


# Accepted tradeoffs for this project:
1. Public subnets instead of private subnets + NAT gateway
    - k3s nodes are placed in public subnets.
    - A NAT gateway costs ~$35/month. For a lab budget this is not justifiable.
    - In a production environment nodes would sit in private subnets. The application load balancer or ingress would be the only internet-facing resource, in a public subnet. Nodes would never have public IPs. NAT gateways (one per AZ for HA) would handle outbound traffic. The cost is justified by the security posture.
2. Single availability zone
    - lab — no HA requirement, and cross-AZ data transfer incurs cost
    - Production would span at minimum 2 AZs (ideally 3) so that a single AZ outage does not take down the service. k3s control plane nodes and worker nodes would be distributed across AZs. NAT gateways would be deployed per AZ to avoid cross-AZ traffic costs.
3. Access to instances over SSH: 
    - Direct SSH with IP restriction. Port 22 is restricted to a known home IP in the security group. No bastion host, no SSM.
    - why: AWS SSM (Session Manager) is AWS-specific. It requires IAM instance profiles, the SSM agent, and either a VPC endpoint or internet access to reach the SSM service. This ties the access model to AWS. A bastion host is portable (it is just a VM with SSH), but adds no value when nodes are already in public subnets — a bastion is primarily useful as the single entry point into a private network.
    - Production would use SSM or a dedicated bastion in a hardened subnet, with no SSH exposed at all. All access would be audited and time-limited.
4. No managed load balancer — single public IP via `--node-external-ip`
    - There is no cloud load balancer in front of the cluster. A single server holds a single public IP, and k3s is told that IP with `--node-external-ip` (`infra/compute/server.tf`). This makes k3s's built-in ServiceLB advertise the public IP on LoadBalancer services — and therefore on the Gateway's status address — so external-dns discovers a routable address and publishes correct Route53 records automatically, exactly as it would in production. Without the flag, ServiceLB reports the node's VPC-private IP, which is useless in public DNS.
    - why: a managed LB (ALB/NLB) is an ongoing monthly cost that isn't justifiable for a lab. Pushing the lab-specific compromise down into the provider-specific `infra/compute` layer keeps the portable `gitops/` tree clean — external-dns and the HTTPRoutes are configured the same as they would be anywhere. (The alternative, baking a Route53-specific target annotation into the HTTPRoutes, would have leaked provider specifics into the portable layer.)
    - consequences: the public IP is **ephemeral** (no Elastic IP), so an instance stop/start or replace changes it — the `k8s.<domain>` record is updated by Terraform on replace, but a bare stop/start would leave a stale advertised IP. Related: k3s has no IRSA, so in-cluster controllers (external-dns, cert-manager) authenticate to AWS via the **node's instance role** — meaning any pod on the node can use those Route53 permissions via IMDS, rather than per-workload credentials.
    - Production would front the ingress with a managed load balancer that has its own stable address; external-dns would read that address from the LoadBalancer service status with no `--node-external-ip`, nodes would not be internet-facing at all, and workloads would get scoped credentials via IRSA/Pod Identity rather than a shared node role.