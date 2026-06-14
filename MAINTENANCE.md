# Maintenance log

Running log of every point that needs periodic attention. Each tracked resource
records its current version, when it was configured, the date to next check, and
a short runbook for updating it.

Keep this current as the infrastructure grows.

## Routine checks

Weekly
- Bastion OS security patches: `ssh root@<bastion> 'apt update && apt list --upgradable'`,
  then `apt upgrade && reboot` if kernel/security updates are pending.
- Confirm the bastion is up and NAT still works (private node can reach the internet).

Monthly
- hcloud Terraform provider: check the registry for a newer release and bump the pin.
- Review Hetzner Cloud Firewall rules (home IP still correct?).
- k3s: check the stable channel (https://update.k3s.io/v1-release/channels) and plan an
  upgrade if behind.

Yearly
- Base image (Ubuntu LTS) release/EOL review; plan rebuild onto a newer LTS if needed.
- Re-read `desired-hetzner-architecture.md` and reconcile drift.

## Tracked resources

### hcloud Terraform provider
- Current version: 1.65.0 (pinned `~> 1.65`)
- Configured: 2026-06-14
- Check by: 2026-07-14 (monthly)
- Runbook: compare against
  https://github.com/hetznercloud/terraform-provider-hcloud/releases. Bump the
  `version` in `infra/hetzner/network/backend.tf`, run `terraform init -upgrade`,
  then `terraform plan` to confirm no unexpected diffs.

### Node base image (Ubuntu)
- Current version: ubuntu-24.04 (LTS, standard support to ~2029-04)
- Used by: bastion (`infra/hetzner/network/variables.tf`, `bastion_image`) and all k3s
  nodes (`infra/hetzner/cluster/variables.tf`, `image`).
- Configured: 2026-06-14
- Check by: 2027-06-14 (yearly)
- Runbook: nodes are cloud-init reproducible. To move to a newer LTS, update the variable
  and recreate the server (`terraform apply -replace=<resource>`). The bastion gets a new
  public IP on recreate — update known_hosts and re-verify NAT. Recreate k3s servers one
  at a time so etcd quorum holds.
- Gotcha (bastion): dual-homed (public eth0 + private enp7s0) and the Ubuntu image does
  NOT auto-configure the secondary private NIC at boot. Handled by the netplan file in
  `infra/hetzner/network/cloud-init/bastion.yaml`. If you change the image/instance type
  and the private NIC comes up DOWN, that file is the place to look.
- Gotcha (nodes): Hetzner gives private-only nodes their IP but NO default route and NO
  working DNS. Both are set explicitly in the netplan written by the node cloud-init
  (`infra/hetzner/cluster/cloud-init/{server,agent}.yaml.tftpl`): default via the network
  gateway 10.0.0.1 (forwards to the bastion NAT per the 0.0.0.0/0 network route) and
  public resolvers 1.1.1.1 / 8.8.8.8. Symptom if broken: cloud-init k3s install fails with
  "Could not resolve host get.k3s.io".

### k3s
- Current version: v1.35.5+k3s1 (pinned via `k3s_version` in
  `infra/hetzner/cluster/variables.tf`)
- Configured: 2026-06-14
- Check by: 2026-07-14 (monthly)
- Runbook: bump `k3s_version` to the new stable. New nodes pick it up via cloud-init.
  To upgrade existing nodes, either re-run the install script on each node with the new
  `INSTALL_K3S_VERSION`, or adopt the system-upgrade-controller later. Always upgrade
  control-plane nodes one at a time (etcd quorum), servers before agents.

### Bastion OS packages (NAT)
- Current: iptables-persistent (from Ubuntu 24.04 repos)
- Configured: 2026-06-14
- Check by: weekly (see Routine checks)
- Runbook: NAT config lives in
  `infra/hetzner/network/cloud-init/bastion.yaml`. Patches apply via normal
  `apt upgrade` on the bastion. If the box is rebuilt, cloud-init re-applies the
  IP-forwarding sysctl and the MASQUERADE rule automatically.
