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
- 4/5 nodes
    - 3 HA k3s control-plane nodes (HA = etcd quorum across the 3)
    - 1/2 workers
    - 5 x ~4.49 EUR = ~25 EUR/mo
- 1 Load Balancer (ingress only): ~6 EUR/mo
    - CCM-managed, provisioned automatically by the Envoy Gateway
      `LoadBalancer` service. Carries app traffic (80/443).
- Bastion / NAT VM (small, e.g. CAX11, ~4 EUR/mo)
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

## gitops
- Bootstrap Flux from IaC (`infra/hetzner/cluster`).
- hcloud cloud-controller-manager (CCM) — provisions the ingress LB, wires node
  addresses, sets correct providerIDs.
- hcloud CSI — volumes (needed by CloudNativePG, Vault, observability).
- cluster-autoscaler — official **hcloud** provider (not an ASG).
- external-dns — talking to Cloudflare.
- cert-manager — DNS-01 **wildcard** certs, **hierarchical** naming
  (`<svc>.<env>.zingdev.xyz` → one wildcard per env: `*.dev`, `*.uat`, `*.prod`).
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
