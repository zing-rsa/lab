# Cluster (Flux bootstrap)

The hinge between the Terraform "push" world and the Flux "pull" world. This
stack runs **once** to install Flux onto the k3s cluster and point it at the
`gitops/` tree in this repo. After that, the cluster manages itself from Git —
you change things by committing, not by re-running Terraform here.

## Prerequisites

1. `compute` applied and the cluster reachable. Fetch the admin kubeconfig per
   `MAINTENANCE.md` §2 (server URL rewritten to `k8s.zingdev.xyz`) to
   `~/.kube/zing-homelab`. Confirm:
   ```bash
   KUBECONFIG=~/.kube/zing-homelab kubectl get nodes
   ```
2. This repo pushed to GitHub.
3. A GitHub PAT (fine-grained, **contents: read/write** on this repo). Put it
   and your repo details in `terraform.tfvars`.

## Usage

```bash
cd infra/cluster
terraform init
terraform apply
```

Terraform connects to the cluster with your local kubeconfig, installs the Flux
controllers (including image automation), commits the `flux-system/` manifests
into `gitops/clusters/homelab/`, and wires the in-cluster sync to GitHub.

## Verify

```bash
flux check
flux get kustomizations          # flux-system, infra-controllers, infra-configs, apps-*
flux get helmreleases -A         # cert-manager, envoy-gateway
KUBECONFIG=~/.kube/zing-homelab kubectl get pods -n dev
```

## What Flux then reconciles

`gitops/clusters/homelab/` is the entrypoint. It applies:

- `infrastructure.yaml` → platform: cert-manager + Envoy Gateway (controllers),
  then the Gateway + Let's Encrypt ClusterIssuer (configs).
- `apps.yaml` → the hello-world app into `dev` / `uat` / `prod` namespaces.

See `gitops/README.md` for the tree and the SDLC flow.

## Note on this being the "local kubeconfig" approach

Bootstrap uses your workstation's kubeconfig, so it must be run from a machine
that has it and that the SG allows on 6443. That's fine for a one-time bootstrap
and re-bootstraps. If you later want this to run from CI, switch to publishing
the kubeconfig into SSM from the server user-data and reading it here instead.
