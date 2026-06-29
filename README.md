# Infra and gitops lab

Infra and gitops setup I use for my personal deployments


# Usage: 

### Finding the clusters kubeconfig
```bash
ssh -J root@${LAB_BSTN_IP} root@${FIRST_CP_IP} 'cat /etc/rancher/k3s/k3s.yaml'
```
> If copying this locally, you need to make sure the endpoint is pointing at the host and port you plan to portfoward to

### Portfoward the k8s api to your local machine:
```bash
# ... acquire kubeconfig, then:
ssh -J root@${LAB_BSTN_IP} -L 6443:127.0.0.1:6443 -N root@10.0.1.00
```

### Connect using k9s: 
```bash
# ... portfoward, then:
export KUBECONFIG=~/path/to/kubeconfig
k9s
```

### Using terraform:
```bash
# ... portfoward, then:
export KUBECONFIG=~/path/to/kubeconfig
export AWS_PROFILE=<creds_with_access_to_backend>
cd iac/cluster
terraform init
```

### Connecting to CNPG:
```bash
# ... portfoward, then:
export KUBECONFIG=~/path/to/kubeconfig
kubectl -n dev port-forward svc/pg-rw 5432:5432
```

### Using bao: 
```bash
# ... portfoward, then:
kubectl -n openbao port-forward svc/openbao 8200:8200
export BAO_ADDR=http://localhost:8200
bao login -method=userpass username=admin password=<password>

bao kv list secret/apps
bao kv put secret/apps/myapp/dev db-username=myapp db-password=<generated>
```


# Deploying applications

Apps live in their own repos and deploy onto this cluster via reusable GitHub Actions workflows
(`.github/workflows/build.yml`, `deploy.yml`) plus a Flux registration under
`gitops/apps/registrations/`. See `docs/deploying-an-app.md` for the full guide — repo layout,
CI/CD wiring, secrets (OpenBao + ESO), per-app database, and dev>uat>prod promotion.

# Bootstrapping:

// WIP

### Prerequisites:

1. AWS profile to use for s3 backend
2. `TF_VAR_lab_flux_ssh_private_key` - the private key for the keypair used for flux to deploy to github
    - the corresponding public key must be registered as an account-level SSH key on the GitHub
      user (Settings → SSH and GPG keys), giving Flux access to every repo that user can read
3. `TF_VAR_hcloud_token` - Hetzner project token, for tf changes
4. A Cloudflare API token (Zone:Read + DNS:Edit), for external-dns and cert-manager
    - not a Terraform var: seeded into OpenBao after bootstrap (`bao kv put secret/cloudflare
      api-token=<token>`) and synced into the cluster by ESO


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
    - GitOps: hybrid model. Terraform (`iac/hetzner/cluster`) bootstraps Flux; Flux
      then reconciles the `gitops/` tree (platform + apps). Promotion dev>uat>prod is a
      Git change.
- A log of all points of maintenance for the infrastructure setup needs to be maintained
    - Servers, k8s, Terraform, etc.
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
- Networking                 `Hetzner`
- DNS                        `Cloudflare`
- GitOps / CD                `Flux (bootstrapped by Terraform)`
- DB                         `Postgres (CloudNativePg)`
- Terraform state            `S3+Dynamo (on AWS)`
- Application layer          `VMs + k3s + helm/kustomize (on Hetzner)`
- Observability              `Self hosted Grafana LGTM`
- Secrets management         `OpenBao + External Secrets Operator (ESO)`
- Ingress                    `Gateway API (Envoy Gateway)`
- Cert management            `cert-manager`
- Backup/DR                  `N/A for now`


# rough approach: 

1. Bootstrap (done)
    - S3 bucket + DynamoDB table for remote state (manual one-time apply)
2. Networking (done)
    - Hetzner Network Setup
    - Bastion/Nat
3. Compute (done): Hetzner instances 
    - server/control plane nodes are bootstrapped
    - k3s installed
4. Platform bootstrap (done) (`iac/hetzner/cluster`):
    - Hetzner CCM (the pre-Flux schedule-unblocker)
    - Autoscaler - manages he scaling of the worker nodes(min: 1)
    - Bootstrap secrets (hcloud token, openbao-init)
    - Flux bootstrapped from Terraform - the Terraform -> GitOps handoff
5. Core k8s via GitOps (`gitops/`)  (scaffolded, pending first reconcile)
    - hcloud CSI driver (`infrastructure/providers/hetzner/`) - default StorageClass
    - Gateway API ingress (Envoy Gateway)
    - Secrets
        - OpenBao (single-node Raft, static-key auto-unseal, declarative self-init) +
        External Secrets Operator syncing OpenBao paths into k8s Secrets
        - Reconciles before the DNS/cert controllers: external-dns and cert-manager source the
        Cloudflare token from OpenBao via ESO, so it must be seeded (`bao kv put secret/cloudflare
        api-token=<token>`) for them to come up
    - external-dns (Cloudflare)
    - cert-manager (DNS-01 wildcards)
7. Observability
    - Grafana LGTM stack
8. DB
    - CloudnativePg

9. Hello world?
10. CI/CD
11. Application?

# Known Limitations: 
- Control plane node 1 is special right now
    - We hardcode it's IP in the --server flags for other CP nodes. 
    - We use it to connect to in connection scripts
    - This isn't an issue for day-to-day operations, however it becomes a problem if we ever need to restart that node
    - Ideally: we setup a load balancer for the CP, and use that IP everywhere. This means the first CP node can be destroyed and traffic is load balanced


# Accepted tradeoffs for this project: