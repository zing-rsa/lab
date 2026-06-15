# /hetzner/platform

Hetzner-specific Kubernetes bootstrap: the cloud glue that must exist before GitOps,
plus the Flux handoff. Provider-specific pieces live here; portable workloads live in
the repo's `gitops/` tree (reconciled by Flux).

Deploys:
- Hetzner CCM (cloud controller manager)
    - clears the uninitialized node taint, assigns providerIDs and node addresses
      (the private IP, for our private-only nodes). Nothing schedules until this runs.
- Hetzner CSI (container storage interface)
    - dynamic PersistentVolumes backed by Hetzner Cloud Volumes (block storage).
    - provides the default StorageClass `hcloud-volumes`.
- cluster-autoscaler (hcloud)
    - scales the worker pool from zero under scheduling pressure. New nodes are
      private-only and join via a DHCP cloud-init.
- Bootstrap secrets (secret-zero)
    - the hcloud token (`kube-system`) and the Cloudflare token (in the cert-manager
      and external-dns namespaces), plus the Flux SSH deploy key. These can't live in
      Vault because Vault runs on what they bootstrap.
- Flux
    - bootstrapped here. From this point on, `gitops/` is reconciled by Flux and changes
      are made by committing to `main`.

# Dependencies
- `../cluster` - read via `terraform_remote_state` for the k3s join token, endpoint and
  version (used by the autoscaler's node cloud-init).
- A reachable cluster API - there is no public endpoint, so fetch the kubeconfig and open
  an SSH tunnel through the bastion before any plan/apply (local 6443 -> cp-0:6443).
- Env vars:
    - `TF_VAR_hcloud_token` - Hetzner API token (CCM, CSI, autoscaler, and the secret)
    - `TF_VAR_cloudflare_api_token` - Cloudflare token (Zone:Read + DNS:Edit)
    - `GITHUB_TOKEN` - repo admin, to register the Flux deploy key (bootstrap only)

# Apply
1. Open the tunnel (see the `../cluster` outputs / root README).
2. `terraform init && terraform apply`
    - `flux_bootstrap_git` pushes a commit to `main` (`gitops/flux-system`); `git pull`
      afterwards to sync local.

See `MAINTENANCE.md` for pinned versions and update runbooks.
