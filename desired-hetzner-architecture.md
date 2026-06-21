# Desired Hetzner architecture

Living design doc — refined as decisions are made. Companion to
`HETZNER-MIGRATION-PLAN.md` (the phased how-to).

# infra

## AWS
- IAC S3/Dynamo state backend (kept — state backend is allowed to be
  provider-specific; pennies/mo, avoids a second bootstrap).

## Cloudflare
- DNS. Native support in both external-dns and cert-manager (no webhooks),
  free, zone-scoped API token.

## Hetzner
- Location `nbg1` (Nuremberg), network zone `eu-central`.
- x86 (`cx`-class) fleet. ARM (CAX) was the original intent for cost, but CAX
  was out of stock in fsn1 at build time; standardised on x86 `cx23`
  (2 vCPU / 4 GiB, ~3.49 EUR/mo) so bastion and nodes share one arch.
- nodes
    - 3 HA k3s control-plane nodes (HA = etcd quorum across the 3), static. Dedicated:
      tainted `CriticalAddonsOnly=true:NoExecute` so no normal workloads run on them.
    - 1 static baseline worker (`worker_count = 1`). REQUIRED, not optional: with the
      control-plane tainted, this is the always-on home for cluster-critical pods that
      don't tolerate the CP taint (CCM, CSI controller, autoscaler, Flux) plus baseline
      apps. Without it nothing could schedule and the autoscaler could never start to
      create more nodes (deadlock).
    - Additional workers: cluster-autoscaler (hcloud pool), min 0 / max 3 `cx23`. Scales
      from zero on top of the static worker under scheduling pressure. Autoscaled nodes
      are untainted (schedulable).
    - ~3.49 EUR per `cx23`/mo (3 CP + 1 worker baseline = ~14 EUR/mo, +~3.49 per
      autoscaled node).
- 1 Load Balancer (ingress only): ~6 EUR/mo
    - CCM-managed, provisioned automatically by the Envoy Gateway
      `LoadBalancer` service. Carries app traffic (80/443).
- Bastion / NAT VM (`cx23`, ~3.49 EUR/mo)
    - **Private-only nodes** — none of the 5 nodes have a public IP.
    - Bastion is the single internet-facing host. Two jobs:
        1. **NAT egress** for the private nodes (iptables MASQUERADE + IP
           forwarding; Hetzner network route `0.0.0.0/0 -> bastion private IP`).
           Without it private nodes can't pull images / reach the internet.
        2. **SSH jump host** — the only way in to the private nodes.

## Access model (consequence of private-only nodes)
- **kubectl** → SSH tunnel through the bastion to a control-plane node's 6443.
  No public API endpoint, no second LB.
- **Node join** → agents are private; they register over the private network
  directly to a control-plane node. No public endpoint, no SSM.
- Bastion SSH locked to home IP via Hetzner Cloud Firewall.

## Networking realities (learned during build, handled in cloud-init)
Hetzner's DHCP does not fully configure these hosts; the cloud-init makes it
deterministic and reproducible:
- **Bastion** is dual-homed (public eth0 + private enp7s0). The image does not
  bring up the *secondary* private NIC at boot — a netplan file
  (`iac/hetzner/network/cloud-init/bastion.yaml`) does. NAT also needs
  ip_forward + a MASQUERADE rule (FORWARD policy is already ACCEPT).
- **Private-only nodes** get their IP but NO default route and NO DNS. The node
  cloud-init sets a default route via the network gateway `10.0.0.1` (which the
  vSwitch forwards to the bastion per the `0.0.0.0/0` route) and explicit
  resolvers (1.1.1.1 / 8.8.8.8). Without these, the in-node k3s install can't
  reach `get.k3s.io`.

## The Terraform / GitOps boundary
The split is NOT "provider-specific vs portable". Portability is a property of
*isolation* — provider coupling fenced into one swappable place — not of which tool
manages it. A `gitops/infrastructure/providers/hetzner/` folder is exactly as portable as
the same charts in Terraform. The real boundary:
- Terraform owns what must exist *before* Flux can reconcile anything, or what has no
  Kubernetes API for Flux to drive.
- GitOps (Flux) owns everything reconcilable once the cluster can schedule pods.

### Stays in Terraform (`iac/hetzner/cluster`)
- Flux — bootstrapped here, then reconciles the `gitops/` tree on `main`. The entry point.
- secret-zero — the hcloud token (`kube-system`), the autoscaler's k3s join-init, and the
  Cloudflare token/namespaces (until Vault). These bootstrap the very platform a secrets
  manager would run on, so they cannot come from in-cluster secrets/Vault (Vault needs CSI
  for storage and CCM to schedule, both of which need the hcloud token — circular).
- hcloud cloud-controller-manager (CCM) — kept here not for portability but because it is
  the schedule-unblocker: it clears the node `uninitialized` taint and wires node
  addresses/providerIDs, so nothing (including Flux's own controllers) schedules until it
  runs. A genuine pre-Flux concern; putting it in gitops would force Flux controllers to
  tolerate the taint. Also provisions the ingress LB.

### Moves to GitOps (`gitops/infrastructure/providers/hetzner/`)
Planned — see `CSI-AUTOSCALER-GITOPS-MIGRATION.md` for the phased how-to.
- hcloud CSI — volumes (needed by CloudNativePG, Vault, observability). Just a chart +
  StorageClass; references the Terraform-owned hcloud secret by name.
- cluster-autoscaler — official **hcloud** provider (not an ASG). References the hcloud
  secret and a Terraform-rendered node-init secret (the k3s join token/endpoint, which
  only the compute stack's state has). Provider config (instance type, region, image, pool
  size) becomes git-tracked values — the swappable provider layer.

## gitops (Flux, `gitops/`)
Portable workloads, where the cloud provider is just config (drop-in replaceable).
- external-dns — talking to Cloudflare.
- cert-manager — DNS-01 **wildcard** certs, one per env. dev/uat are prefixed
  (`<svc>.dev.zingdev.xyz` → `*.dev`, same for uat). **prod lives at the apex**:
  `<svc>.zingdev.xyz` served by `*.zingdev.xyz`, plus the bare apex `zingdev.xyz`
  listed explicitly in the cert (a wildcard does not match the bare apex). No
  `*.prod` — env prefixes were dropped for prod since the apex is the public face.
- Gateway API ingress (Envoy Gateway).
- CloudNativePG — in-cluster Postgres (HA, automated backups/PITR to
  object storage). Most portable + most learning vs. RDS.

## Accepted tradeoffs
- **Egress SPOF:** a single bastion/NAT. If it dies, inbound app traffic and
  running pods are fine, but anything outbound breaks (app external calls, image
  pulls, cert renewal, external-dns, Flux, autoscaler). Lab-accepted; real prod
  would run HA NAT. Mitigate with fast, cloud-init-reproducible rebuild.

## Open / revisit later
- HA admin access (kube-vip control-plane VIP) — only if SSH-tunnel kubectl
  becomes annoying.
- DB secret handling → fold into the Vault goal (in-cluster Secrets for now).
