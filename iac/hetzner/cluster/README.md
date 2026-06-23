# /hetzner/cluster

Hetzner-specific Kubernetes bootstrap: the cloud glue that must exist before GitOps,
plus the Flux handoff. Provider-specific pieces live here; portable workloads live in
the repo's `gitops/` tree (reconciled by Flux).

The boundary is "must exist before Flux can reconcile, or has no Kubernetes API to drive"
stays here; everything reconcilable once the cluster can schedule moves to `gitops/`. That
is NOT the same as "provider-specific" — provider-coupled-but-reconcilable glue (the CSI
driver) lives in gitops under `infrastructure/providers/hetzner/`. Portability comes from
isolating the coupling into one swappable place, not from which tool manages it.

Deploys:
- Hetzner CCM (cloud controller manager)
    - clears the uninitialized node taint, assigns providerIDs and node addresses
      (the private IP, for our private-only nodes). Nothing schedules until this runs, so
      it is a genuine pre-Flux concern. Also sets the cluster-wide ingress LB defaults.
- Bootstrap secrets (secret-zero)
    - the hcloud token (`kube-system`) and the Cloudflare token (in the cert-manager
      and external-dns namespaces), plus the Flux SSH deploy key. These can't live in
      Vault because Vault runs on what they bootstrap.
- Flux
    - bootstrapped here. From this point on, `gitops/` is reconciled by Flux and changes
      are made by committing to `main`.

# Dependencies
- A reachable cluster API - there is no public endpoint, so fetch the kubeconfig and open
  an SSH tunnel through the bastion before any plan/apply (local 6443 -> cp-0:6443).
- Env vars:
    - `TF_VAR_hcloud_token` - Hetzner API token (CCM and the kube-system secret the
      gitops CSI driver also reads)
    - `TF_VAR_cloudflare_api_token` - Cloudflare token (Zone:Read + DNS:Edit)
    - `GITHUB_TOKEN` - repo admin, to register the Flux deploy key (bootstrap only)

# Apply
1. Open the tunnel (see the `../compute` outputs / root README).
2. `terraform init && terraform apply`
    - `flux_bootstrap_git` pushes a commit to `main` (`gitops/flux-system`); `git pull`
      afterwards to sync local.

See `MAINTENANCE.md` for pinned versions and update runbooks.
