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
- cluster-autoscaler (hcloud provider)
    - owns EVERY worker node (there are no static workers). Creates private-only Hetzner
      servers that join k3s via the autoscaler-agent cloud-init, from `min` (>=1, a warm
      worker) up to `max` under scheduling pressure. Provider-specific cloud glue, coupled
      to the cluster (needs the join token/endpoint/version from the compute stack's state,
      read in `data.tf`), so it sits here next to the CCM rather than in `gitops/`. Pinned
      to the control plane (nodeSelector on the control-plane role + a `CriticalAddonsOnly`
      toleration): the CP nodes are the only stable, non-ephemeral nodes, so the controller
      that recovers the cluster must not ride an autoscaled worker that can die. This also
      lets it bootstrap the first worker from zero.
- Bootstrap secrets (secret-zero)
    - the hcloud token (`kube-system`) and the Cloudflare token (in the cert-manager
      and external-dns namespaces). These can't live in Vault because Vault runs on what
      they bootstrap.
- Flux
    - bootstrapped here. From this point on, `gitops/` is reconciled by Flux and changes
      are made by committing to `main`.

# Flux auth (no GitHub token)

Flux authenticates to the repo with an SSH deploy key registered out of band — there is no
`github` provider and no `GITHUB_TOKEN`. Terraform never calls the GitHub API, so routine
applies (and a one-command spin-up) need no token. The deploy key is a one-time repo setup
(like the S3 state bucket), reused across teardown/rebuild.

One-time setup:
1. Generate a keypair (outside the repo):
   `ssh-keygen -t ecdsa -b 256 -C "flux-lab" -f ~/.ssh/flux-lab-deploy -N ""`
2. Add the public half as a deploy key WITH write access (bootstrap commits the gotk
   manifests): repo → Settings → Deploy keys → Add, or
   `gh repo deploy-key add ~/.ssh/flux-lab-deploy.pub --title flux-lab --allow-write`
3. Supply the private half as `TF_VAR_flux_ssh_private_key` (a sensitive var, so it slots
   into terragrunt inputs / a secrets store):
   `export TF_VAR_flux_ssh_private_key="$(cat ~/.ssh/flux-lab-deploy)"`

# Dependencies
- The `../compute` stack applied: its remote state supplies the k3s join token, endpoint,
  and version that the autoscaler bakes into new worker nodes (read via `data.tf`).
- A reachable cluster API - there is no public endpoint, so fetch the kubeconfig and open
  an SSH tunnel through the bastion before any plan/apply (local 6443 -> cp-0:6443).
- The Flux deploy key registered as above.
- Env vars:
    - `TF_VAR_hcloud_token` - Hetzner API token (CCM and the kube-system secret the
      gitops CSI driver also reads)
    - `TF_VAR_cloudflare_api_token` - Cloudflare token (Zone:Read + DNS:Edit)
    - `TF_VAR_flux_ssh_private_key` - the Flux deploy key's private half (PEM)

# Apply
1. Open the tunnel (see the `../compute` outputs / root README).
2. `terraform init && terraform apply`
    - `flux_bootstrap_git` pushes a commit to `main` (`gitops/flux-system`); `git pull`
      afterwards to sync local.

See `MAINTENANCE.md` for pinned versions and update runbooks.
