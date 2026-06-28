# /hetzner/cluster

Hetzner-specific Kubernetes bootstrap - exists primarily to provision what is needed to spin flux and hand over to that. 

# Deploys:
- Hetzner CCM (cloud controller manager)
    - clears the uninitialized node taint, assigns providerIDs and node addresses
      (the private IP, for our private-only nodes). Nothing schedules until this runs, so it must come before flux.
      Also sets the cluster-wide ingress LB defaults.
- cluster-autoscaler (hcloud provider)
    - Owns the worker node pool (there are no static workers). Creates private-only Hetzner
      servers that join k3s via the autoscaler-agent cloud-init.
    - Needs the join token/endpoint/version from the compute stack's state, so it sits here next to the CCM rather than in `gitops/`. 
      Pinned to the control plane because it should not orchestrate the workers from a worker. 
- Bootstrap secrets (secret-zero)
    - the hcloud token (`kube-system`)
    - the `openbao-init` secret (static seal key + admin password) in the `openbao` namespace
      (the only namespace Terraform creates — it must exist before this secret)
    - the Cloudflare token is NOT here — it lives in OpenBao, seeded out of band and synced by
      ESO into the cert-manager and external-dns namespaces (which Flux owns)
- Flux
    - bootstrapped here. From this point on, `gitops/` is reconciled by Flux and changes
      are made by committing to `main`.

# Notes: 
- Flux auth (to github) is done via a deloy key that is registered on the repo. This must be created out-of-band and set in vars(see `terraform.tfvars.example`)

# Dependencies
- `../compute`
- A reachable cluster API - see `README.MD` notes about port-forwarding
- The Flux deploy key mentioned above
- Env vars:
    - `TF_VAR_lab_hcloud_token` - Hetzner API token
    - `TF_VAR_lab_flux_ssh_private_key` - the Flux deploy key's private half (PEM)
