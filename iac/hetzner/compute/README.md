# /hetzner/compute

Hetzner specific provisioning for the cluster infrastructure itself
- K3s control plane nodes (3, HA etcd). Tainted `CriticalAddonsOnly=true:NoExecute`, so no
  normal workloads run on them — but the node-lifecycle controllers (CoreDNS, hcloud CCM,
  cluster-autoscaler) tolerate the taint and run here, as the always-on home they need.
- No static workers. Every worker is created by the cluster-autoscaler in `../cluster`,
  from zero, under scheduling pressure.

Notes:
- `user_data` (cloud-init) is `ignore_changes`d so an edit never silently recreates a
  running node. Roll cloud-init changes intentionally, one node at a time, with
  `terraform apply -replace=hcloud_server.control_plane[N]`.
- Outputs the k3s join token (sensitive), endpoint and version, consumed by `../cluster`
  (autoscaler) via `terraform_remote_state`.

# Dependencies:
- `../network`
