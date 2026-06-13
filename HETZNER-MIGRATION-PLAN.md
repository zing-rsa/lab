# Hetzner port: a second, more prod-shaped provider implementation

Plan for standing up the **same platform** on Hetzner Cloud *alongside* the
existing AWS stack — not replacing it. Companion to `README.md` (project goals)
and `ROLLOUT-PLAN.md` (the AWS ingress→DNS→HTTPS work).

**Sequencing:** finish the AWS rollout first (`ROLLOUT-PLAN.md` Phases 1–3).
This document is the pick-up point afterward. Nothing here touches the AWS
stacks; they stay live and deployable.

Status legend: ✅ done · 🔄 in progress · ⬜ not started

---

## Why Hetzner, and why it gets us *closer* to prod

Almost every compromise in the AWS build (README "Accepted tradeoffs" + the
`--node-external-ip` hack in `ROLLOUT-PLAN.md`) exists because an AWS networking
primitive costs money. On Hetzner those primitives are free or cheap, so we can
**remove the compromises instead of working around them**:

| AWS compromise | Driver | Hetzner replacement |
|---|---|---|
| No managed LB → `--node-external-ip` + ServiceLB hack | NLB/ALB cost | Managed Cloud LB (~€6/mo) via official **hcloud Cloud Controller Manager**. external-dns reads the LB address from the Gateway status, exactly like prod. The whole hack disappears. |
| Public subnets, no NAT (~$35/mo) | NAT gateway cost | **Private Networks free**, **Cloud Firewalls free**. Nodes have no public IP; only the LB is internet-facing. The real prod topology, at ~€0 extra. |
| Single AZ | cross-AZ cost | Servers across **locations in one network zone** (`eu-central`: Falkenstein/Nuremberg/Helsinki) share the free private network → HA closer to multi-AZ. |
| SSH allowlist instead of bastion | SSM is AWS-only | A small bastion that doubles as the NAT egress gateway — portable, just a VM. |

**The core win:** the entire `gitops/` tree (Flux, Envoy Gateway, cert-manager,
external-dns, apps, dev/uat/prod overlays) deploys **unchanged**. Only the
provider-specific `infra/` layer gets a parallel implementation — which the
README already says is allowed to be provider-specific. This is the strongest
possible proof of the project's #1 goal (portability).

---

## Target architecture

```
                 Internet
                    │
            ┌───────▼────────┐   public IP (stable)
            │ Hetzner Cloud  │   provisioned by hcloud-ccm for the
            │ Load Balancer  │   Envoy Gateway LoadBalancer service
            └───────┬────────┘
                    │  (private network, free)
        ┌───────────┼───────────────┐
        │           │               │
   ┌────▼───┐  ┌────▼────┐     ┌─────▼─────┐
   │ server │  │ agent 1 │ ... │  bastion  │ public IP
   │  k3s   │  │  k3s    │     │ + NAT/SSH │ (only SSH-exposed host)
   └────────┘  └─────────┘     └───────────┘
   no public IP, no public IP        │
   egress via NAT  egress via NAT    └── outbound NAT for private nodes
```

Key differences from the AWS build:
- **Ingress:** real managed LB (CCM-provisioned) instead of ServiceLB+node IP.
- **Nodes:** private-only; egress through the bastion/NAT, not direct.
- **No IMDS dance:** Terraform already knows every server's IP at create time,
  so IPs are templated straight into cloud-init / the API TLS SAN. No
  `--node-external-ip`, no metadata self-discovery.
- **ServiceLB disabled:** `--disable servicelb` on k3s; the CCM owns
  LoadBalancer services.

---

## Architectural decisions to lock before starting

These change the shape of the work. Defaults recommended; revisit if needed.

1. **Where does the hcloud CCM (+ CSI) live?**
   It's the *one* piece of in-cluster software that is provider-specific.
   - **Recommended:** install it from the `infra/cluster` Terraform bootstrap
     (a Helm release), the same provider-specific layer that bootstraps Flux.
     This keeps the shared `gitops/infrastructure/` tree 100% portable.
   - Alternative: a Hetzner-only kustomize overlay under
     `gitops/clusters/hetzner/`. Cleaner GitOps story but leaks provider glue
     into the gitops tree.

2. **DNS provider.**
   - **Recommended (fast):** keep **Route53**. Zero gitops change; external-dns
     is already configured for it. Cross-provider, but allowed.
   - Alternative (full decouple): move to **Hetzner DNS** (free) via the
     external-dns + cert-manager webhook providers. Do this as a later, separate
     step once the cluster is healthy.

3. **Cloud-controller credentials.**
   There is no instance-profile→cloud-API path like AWS. external-dns /
   cert-manager authenticate via a **Kubernetes Secret**:
   - Route53 → scoped IAM user access key.
   - Hetzner DNS → hcloud DNS API token.
   This is a regression in secret-handling vs the AWS node role — feed it into
   the Vault goal later. For now, a sealed/SOPS-encrypted Secret or a manually
   created Secret is fine.

4. **State backend.**
   - **Recommended (fast):** reuse the **existing AWS S3 + Dynamo** backend for
     the Hetzner stacks too. State location is allowed to be provider-specific;
     reusing it avoids a second bootstrap.
   - Alternative (full decouple): **Hetzner Object Storage** (S3-compatible) +
     Terraform native S3 lockfile (`use_lockfile`, TF ≥1.10, no Dynamo needed).

5. **TLS challenge.** With a real public LB, **HTTP-01 via Gateway API** becomes
   trivial (no dynamic-IP problem) — simpler than the DNS-01 dance the AWS plan
   needed. Recommended unless wildcards are required.

---

## Repo layout

Preserve AWS; add a parallel Hetzner tree. Two options:

- **Option A — sibling provider dirs (recommended, explicit):**
  ```
  infra/
    aws/        # move existing bootstrap,networking,compute,dns,cluster here
    hetzner/    # new: networking, compute, cluster (+ object-storage if used)
  gitops/
    infrastructure/   # shared, unchanged
    apps/             # shared, unchanged
    clusters/
      lab/            # existing AWS cluster
      hetzner/        # new: same refs, provider-specific overlay if any
  ```
- **Option B — provider toggle in one stack:** more "elegant," but mixes two
  providers' state and resources; harder to reason about. Not recommended for a
  learning lab where clarity matters.

Moving the AWS dirs under `infra/aws/` is a `git mv` + backend/path fixups; do
it as the first Hetzner-phase commit so AWS history is preserved and both trees
sit symmetrically.

---

## Phases

### Phase H0 — Decisions + repo reshape ⬜
- Lock the 5 decisions above.
- `git mv` AWS stacks under `infra/aws/`; fix relative paths / remote-state refs.
- Add `gitops/clusters/hetzner/` skeleton (copy of `lab/`, repoint paths).
- Verify AWS still plans clean from its new location (no apply needed).

### Phase H1 — Hetzner bootstrap + networking ⬜
- (If decoupling state) `infra/hetzner/bootstrap`: Object Storage bucket +
  backend config. Otherwise reuse AWS S3.
- `infra/hetzner/networking`:
  - `hcloud_network` + `hcloud_network_subnet` in `eu-central`.
  - `hcloud_firewall` for nodes (allow intra-network; deny public inbound).
  - `hcloud_firewall` for bastion (SSH from home IP only).
- Output network id/subnet for compute to consume.

### Phase H2 — Bastion / NAT gateway ⬜
- One small server (e.g. CAX11 ARM, ~€4/mo) with a public IP.
- Roles: SSH jump host **and** SNAT egress for the private nodes
  (`iptables` masquerade + IP forwarding via cloud-init), since private-only
  Hetzner servers have no outbound path otherwise.
- This is the portable stand-in for the prod bastion + NAT the README describes.

### Phase H3 — Compute (k3s server + agents) ⬜
- `infra/hetzner/compute`:
  - `random_password` k3s token (same as AWS) injected via cloud-init —
    **no SSM needed**; TF templates it directly into server + agent user-data.
  - Server `hcloud_server`, **private-only**, attached to the network. k3s:
    `--disable traefik --disable servicelb`, `--tls-san <api-fqdn>` (+ LB/bastion
    as needed). API IP injected from TF, not IMDS.
  - Agents: static N to start. For the scaling goal, note **cluster-autoscaler
    has an official hcloud provider** — wire it in later rather than an ASG.
  - Default outbound route via the bastion NAT.

### Phase H4 — Cluster bootstrap: CCM + CSI + Flux ⬜
- `infra/hetzner/cluster`:
  - Helm release **hcloud-cloud-controller-manager** (with `networks` support)
    — provisions LBs and wires node addresses.
  - Helm release **hcloud-csi** (volumes; needed for Vault/observability/DB
    state later).
  - `flux_bootstrap_git` pointed at `gitops/clusters/hetzner/` in the same repo.
- Flux then converges the shared infrastructure + apps tree.

### Phase H5 — Ingress over the managed LB ⬜
- Confirm the Envoy Gateway `LoadBalancer` service triggers the CCM to create a
  **Hetzner LB** with a stable public IP.
- **Wrinkle:** Hetzner LB tuning (location, network attach, algorithm) is set via
  **service annotations** (`load-balancer.hetzner.cloud/*`). Envoy Gateway
  manages that service, so set annotations through its `EnvoyProxy` CRD /
  Gateway config — likely the only provider-specific patch in the gitops tree
  (keep it in the `clusters/hetzner/` overlay).
- Verify `kubectl get gateway main -n envoy-gateway-system` shows the **LB**
  public IP — no `--node-external-ip` needed.

### Phase H6 — external-dns ⬜
- Same external-dns config as AWS, but:
  - Credentials via Secret (decision #3), not a node role.
  - If Hetzner DNS (decision #2): swap to the webhook provider.
- It reads HTTPRoute hostnames + the LB address and writes records. Verify
  `hello.dev.<domain>` resolves to the LB.

### Phase H7 — HTTPS ⬜
- cert-manager `ClusterIssuer`, **HTTP-01 via Gateway API** (recommended) now
  that the LB makes port 80 reliably reachable; or DNS-01 with the chosen DNS
  provider for wildcards.
- Start on Let's Encrypt **staging**, then switch to production. Add the 443
  listener referencing the issued secret.

### Phase H8 — Parity check + docs ⬜
- Same `curl` / browser checks as the AWS rollout, against the Hetzner FQDNs.
- Update `MAINTENANCE.md` with Hetzner-specific points (LB, CCM/CSI upgrades,
  bastion/NAT, hcloud token rotation).
- Update README "Stack choices" / "Accepted tradeoffs" to record which AWS
  compromises Hetzner removed and which new ones it introduced (in-cluster
  cloud credentials; EU-centric regions; no managed Postgres).

---

## Rough monthly cost (eu-central, approximate)

| Item | Spec | ~€/mo |
|---|---|---|
| Server | CX22 / CAX11 | 4 |
| Agent ×1 | CX22 / CAX11 | 4 |
| Bastion + NAT | CAX11 | 4 |
| Load Balancer | LB11 | 6 |
| Primary IPv4 ×2 (LB + bastion) | | 1 |
| Network + firewalls | | free |
| State (if Hetzner Object Storage) | | ~5 |
| **Total** | | **~18–24** |

Comparable to (often cheaper than) the AWS lab — but now with private nodes, a
real managed LB, and HA-capable placement. Scale agents to zero when idle.

---

## What stays identical (the portability proof)

Untouched across the port:
- `gitops/infrastructure/` controllers + configs (Envoy Gateway, cert-manager,
  GatewayClass, Gateway, ClusterIssuer shape).
- `gitops/apps/` — base + dev/uat/prod overlays, hello-world, HTTPRoutes.
- Flux model, promotion-via-Git workflow, CI/CD design.

Provider-specific deltas, all confined to `infra/hetzner/` + a thin
`gitops/clusters/hetzner/` overlay:
- LB via CCM instead of ServiceLB+`--node-external-ip`.
- cloud-init secret injection instead of SSM.
- in-cluster Secret credentials instead of the node IAM role.
- LB service annotations for Hetzner tuning.
