# Process followed:

1. Create an account on cloud provider(AWS chosen here)
    - create an IAM user and use this going forward
2. Create a bootstrapping terraform project
    - used as the initial bootstrapping setup to create s3+dynamo buckets for shared state.
    - creates iac role (to be assumed by terraform in future)
3. Execute the bootstrapping tf project
    - S3 and Dynamo state setup!
    - iac role created!
4. Start planning networking seutp
- Decide on AZ's
- Dcide w



---

# Architecture Notes & Tradeoffs

A running log of decisions made during setup, the tradeoffs involved, and how the approach differs from a production environment.

---

## Networking: Public subnets instead of private subnets + NAT gateway

**Decision:** k3s nodes are placed in public subnets.

**Why:** A NAT gateway costs ~$35/month. For a homelab budget this is not justifiable.

**Tradeoffs:**

| | Public subnets (current) | Private subnets + NAT gateway |
|---|---|---|
| Cost | Free | ~$35/month per AZ |
| Security | Nodes have public IPs — attack surface is larger | Nodes have no public IPs — internet cannot reach them directly |
| Mitigation | Strict security groups limit inbound traffic to specific ports/IPs | Security groups still needed, but defense-in-depth is stronger |
| Complexity | Simpler | NAT gateway + route tables to manage |

**Mitigation in place:** Security groups are configured to allow only necessary inbound traffic (e.g. SSH from a known IP, HTTPS from anywhere for ingress). No ports are open to `0.0.0.0/0` except 80/443 for the ingress controller.

**How this differs from production:** In a production environment nodes would sit in private subnets. The application load balancer or ingress would be the only internet-facing resource, in a public subnet. Nodes would never have public IPs. NAT gateways (one per AZ for HA) would handle outbound traffic. The cost is justified by the security posture.

---

## Networking: Single availability zone

**Decision:** All resources deployed in one AZ (`eu-west-1a`).

**Why:** Homelab — no HA requirement, and cross-AZ data transfer incurs cost.

**How this differs from production:** Production would span at minimum 2 AZs (ideally 3) so that a single AZ outage does not take down the service. k3s control plane nodes and worker nodes would be distributed across AZs. NAT gateways would be deployed per AZ to avoid cross-AZ traffic costs.

---

## Instance access: Direct SSH with IP restriction

**Decision:** SSH directly to nodes. Port 22 is restricted to a known home IP in the security group. No bastion host, no SSM.

**Why — portability:** AWS SSM (Session Manager) is AWS-specific. It requires IAM instance profiles, the SSM agent, and either a VPC endpoint or internet access to reach the SSM service. This ties the access model to AWS. A bastion host is portable (it is just a VM with SSH), but adds no value when nodes are already in public subnets — a bastion is primarily useful as the single entry point into a private network.

Direct SSH with a restricted security group rule is the most portable pattern — it works identically on any cloud provider or bare metal.

**How this differs from production:** Production would use SSM or a dedicated bastion in a hardened subnet, with no SSH exposed at all. All access would be audited and time-limited. SSH key distribution would be managed (e.g. via AWS Systems Manager or a secrets manager). Direct SSH to production nodes with a static IP allowlist is considered poor practice at scale.
