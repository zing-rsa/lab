# /hetzner/compute

Hetzner specific provisioning for the cluster infrastructure itself

# Deploys
- K3s control plane nodes (3, HA etcd). Tainted `CriticalAddonsOnly=true:NoExecute`
  - No normal workloads run on them, except for some exceptions.
      - cluster-autoscaler - since the worker pool is managed entirely by the autoscaler, it must live on the control plane so it can startup at bootstrapping time
      - hcloud CCM - must start up at bootstrapping time so nodes can be initialized
      - CoreDNS
- No static workers. Every worker is created by the cluster-autoscaler in `../cluster`, from zero, under scheduling pressure.

# Notes:
- `user_data` (cloud-init) is `ignore_changes`d so an edit never silently recreates a
  running node. Roll cloud-init changes intentionally, one node at a time, with
  `terraform apply -replace=hcloud_server.control_plane[N]`.
- Outputs the k3s join token (sensitive), endpoint and version, consumed by `../cluster`
  (autoscaler) via `terraform_remote_state`.
- Uses SSH keys from the network stack via outputs to register `authorized_keys` on nodes

# Dependencies:
- `../network`
- Env vars:
    - `TF_VAR_lab_hcloud_token` - Hetzner API token
