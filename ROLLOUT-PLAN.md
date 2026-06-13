# Rollout plan: working ingress → external-dns → HTTPS

The plan for getting `hello.<env>.zingdev.xyz` resolving and served over HTTPS,
following the "path B" approach (teach k3s its public IP). Companion to
`OVERVIEW.md` (the what/why of the whole system).

Status legend: ✅ done · 🔄 in progress · ⬜ not started

---

## Why we're doing this (the short rationale)

In a production setup the ingress sits behind a managed load balancer with its
own stable public address; tools like external-dns just read that address from
the cluster and publish it to DNS automatically. We deliberately skipped the
load balancer (it costs money — this is a lab) and run a **single server with a
single public IP**.

The problem that creates: k3s's built-in mini-load-balancer (ServiceLB) only
knows the server's **private** IP (`10.0.1.123`), which is meaningless on the
public internet. So when external-dns asks the cluster "what address should I
publish?", the cluster's honest answer is wrong.

**Path B** fixes this at the source: we tell k3s its public IP with
`--node-external-ip`. Then ServiceLB advertises the public IP on LoadBalancer
services (and therefore on the Gateway's status address), and external-dns works
**exactly as it would in production** — it discovers the real address and writes
the record itself, with no manual hints baked into the app manifests.

The trade-off: changing the server's startup script replaces the instance, which
wipes this single-node cluster and means re-bootstrapping Flux. Cheap to do now
(only hello-world is running); the `gitops/` tree and the repo are untouched, so
Flux re-converges everything on its own.

See "Why `--node-external-ip`, in more depth" at the bottom.

---

## Phase 0 — Unblock the Gateway ✅

**Problem found:** there was no `GatewayClass eg`. The gateway-helm chart
installs the Envoy Gateway controller + CRDs but does **not** create a
GatewayClass. Without it the `main` Gateway sits in "Waiting for controller"
forever and no Envoy proxy is provisioned — nothing is reachable, even on HTTP.
(Flux still showed everything "green" because the YAML *applied* fine; the
working Gateway it was supposed to produce never materialised. Lesson:
reconciled ≠ functional.)

**Fix:** declared `GatewayClass eg` →
`gitops/infrastructure/configs/gatewayclass.yaml`, added to that folder's
kustomization, corrected the misleading comment in `envoy-gateway.yaml`.

**Verified:** after Flux applied it, the Gateway became `Programmed`, a
data-plane proxy service appeared, and a hostname-routed request returned the
app:
```bash
curl -s -H "Host: hello.dev.zingdev.xyz" http://<server-public-ip>/
# → Server name: hello-world-...  ✅
```
(Routing works because traffic reaches the node's real public IP and ServiceLB
forwards port 80 to Envoy — independent of the private IP shown in the Gateway
status. That status IP is what Phase 1 corrects.)

---

## Phase 1 — `--node-external-ip` + Route53 IAM 🔄  (rebuild)

**Code changes (done, in working tree):**
- `infra/compute/server.tf` — fetch the private IP from IMDS and pass
  `--node-ip <private>` + `--node-external-ip <public>` to the k3s server
  install.
- `infra/compute/agents.tf` — same flags via `INSTALL_K3S_EXEC` on the agent
  launch template (free now; ASG desired=0).
- `infra/compute/iam.tf` — Route53 permissions on the node role. k3s has no
  IRSA, so in-cluster controllers (external-dns, cert-manager) authenticate to
  AWS via the node's instance profile. Zone-scoped writes to the hosted zone;
  discovery/change-status actions are `*` (AWS can't scope them).

**Runbook (run from repo root; this REPLACES the server and wipes the cluster):**

> Make sure the Phase 0 commit is pushed first, so the fresh cluster picks up
> the GatewayClass when Flux re-converges.

1. Review the plan — expect `aws_instance.server` to be **replaced**, the node
   policy updated in place, the agent launch template versioned, and the
   `k8s.zingdev.xyz` A record updated:
   ```bash
   cd infra/compute
   AWS_PROFILE=zing terraform plan
   ```
2. Apply (wipes the cluster). ~2–3 min for the instance, +60–90s for k3s:
   ```bash
   AWS_PROFILE=zing terraform apply
   ```
3. Re-fetch the kubeconfig (new server = new certs; public IP will differ, which
   is why we connect via the `k8s.zingdev.xyz` name Terraform just re-pointed):
   ```bash
   cd ..
   SERVER_IP=$(AWS_PROFILE=zing terraform -chdir=compute output -raw server_public_ip)
   API_FQDN=$(AWS_PROFILE=zing terraform -chdir=dns output -raw k8s_api_fqdn)
   echo "new server: $SERVER_IP"
   ssh ubuntu@$SERVER_IP "sudo cat /etc/rancher/k3s/k3s.yaml" \
     | sed "s|https://127.0.0.1:6443|https://${API_FQDN}:6443|" \
     > ~/.kube/zing-lab
   chmod 600 ~/.kube/zing-lab
   ```
4. Confirm the cluster is back and now advertises its public IP:
   ```bash
   export AWS_PROFILE=zing KUBECONFIG=~/.kube/zing-lab
   kubectl get nodes -o wide      # EXTERNAL-IP column = public IP
   ```
5. Re-bootstrap Flux (empty cluster → reinstall, then it re-converges the tree):
   ```bash
   cd infra/cluster
   AWS_PROFILE=zing terraform apply
   ```
   If it reports **"No changes"** (state still thinks Flux exists because the
   manifests are still in Git), force it — this re-commits the `flux-system/`
   manifests (brief Git churn, expected) and reinstalls Flux:
   ```bash
   AWS_PROFILE=zing terraform apply -replace=flux_bootstrap_git.this
   ```
6. Verify the payoff — the Gateway `ADDRESS` is now the **public** IP, not
   `10.0.1.123`:
   ```bash
   export AWS_PROFILE=zing KUBECONFIG=~/.kube/zing-lab
   kubectl get kustomizations -A                     # all Ready
   kubectl get gateway main -n envoy-gateway-system   # ADDRESS = public IP
   ```

---

## Phase 2 — external-dns ⬜

Deploy external-dns as a platform controller
(`gitops/infrastructure/controllers/`) configured for AWS/Route53, source =
Gateway API HTTPRoutes, zone filtered to `zingdev.xyz`, with a TXT-record
registry so it only ever touches records it owns. It authenticates via the node
role (Phase 1). It reads each HTTPRoute's hostname + the parent Gateway's
(now public) address and writes the matching A records — no annotations on the
app manifests. Verify records appear in Route53 and `curl http://hello.dev.zingdev.xyz`
works for real.

## Phase 3 — HTTPS ⬜

Finish the Let's Encrypt `ClusterIssuer` (zone ID `Z092656412SU9NLZSNI6H` +
the Route53 perms from Phase 1), using the **DNS-01** challenge (works behind a
dynamic IP, no inbound needed). Start on the Let's Encrypt **staging** server to
avoid rate limits; add port-443 listeners to the Gateway referencing
cert-manager-issued secrets; verify the cert flow; then switch the issuer to
**production** for browser-trusted certs.

---

## Why `--node-external-ip`, in more depth

- **What ServiceLB does:** k3s ships a tiny built-in load-balancer controller
  ("ServiceLB" / klipper). When a Service is `type: LoadBalancer` (Envoy Gateway
  creates one for the proxy), ServiceLB schedules a small pod that binds the
  service's ports (80/443) directly on the node's host and forwards them to the
  proxy. It also fills in the Service's "external address" so other tools can
  discover it.
- **The address it reports:** by default ServiceLB reports the node's
  *InternalIP*. On EC2 that's the VPC-private `10.0.1.123` — routable only
  inside AWS. With `--node-external-ip`, k3s records the public IP as the node's
  *ExternalIP*, and ServiceLB reports **that** instead.
- **Why it matters to external-dns:** external-dns publishes whatever address
  the cluster reports for the ingress. Private IP → broken public DNS. Public IP
  → correct A records, discovered automatically — the production-shaped flow.
- **Why traffic already worked in Phase 0 anyway:** reachability doesn't depend
  on the reported address. The node genuinely has a public IP (EC2), the
  firewall allows 80/443, and ServiceLB binds those ports on the host. So a
  request to the public IP reaches Envoy regardless. `--node-external-ip` only
  fixes what the cluster *advertises*, which is what automated DNS needs.
- **Why it forces a rebuild:** the flag lives in the k3s install command in the
  server's user-data. Terraform treats a user-data change as "replace the
  instance," and user-data only runs at first boot — so the clean, declarative
  way to apply it is to let the instance be replaced.
- **Why it's the "right" place for the compromise:** the project's stated goal
  is that the **app/platform layer (the `gitops/` tree) stays portable and
  clean**, while the **provider-specific Terraform layer is allowed to be
  provider-specific**. Path B keeps the lab-specific hack (`--node-external-ip`)
  down in `infra/compute` and leaves external-dns configured exactly as it would
  be in production. Path A would have done the opposite — a Route53-specific
  `target` annotation baked into the portable HTTPRoutes.
