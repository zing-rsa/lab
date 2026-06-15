# /hetzner/cluster

Hetzner specific provisioning for the cluster infrastructure itself
- K3s control plane nodes (3, HA etcd). Dedicated: tainted
  `CriticalAddonsOnly=true:NoExecute`, so no normal workloads run on them.
- K3s workers - one static baseline worker (`worker_count`); more are added by the
  cluster-autoscaler in `../platform`.

Notes:
- `user_data` (cloud-init) is `ignore_changes`d so an edit never silently recreates a
  running node. Roll cloud-init changes intentionally, one node at a time, with
  `terraform apply -replace=hcloud_server.control_plane[N]`.
- Outputs the k3s join token (sensitive), endpoint and version, consumed by `../platform`
  (autoscaler) via `terraform_remote_state`.

# Dependencies:
- `../network`
