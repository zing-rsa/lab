# Maintenance

Operational reference for recurring maintenance points across the lab infra. Each section answers: *when does this need updating?* and *what's the exact procedure?*

---

## 1. Home IP rotation (SSH + kubectl access)

The networking stack allowlists a single home IP (`var.ssh_cidr`) for both SSH (port 22) and the k3s API (port 6443). When the ISP rotates the IP, both stop working.

1. Put your current IP inside `infra/networking/terraform.tfvars`:
```bash
ssh_cidr = "<new-ip>/32"
```
2. Apply:
```bash
cd infra/networking
terraform apply
```

## 2. Fetching the admin kubeconfig

The k3s admin kubeconfig lives at `/etc/rancher/k3s/k3s.yaml` on the server (root-readable only) with `127.0.0.1` as the server URL. To use it from your workstation, rewrite the URL to the DNS name:

```bash
SERVER_IP=$(terraform -chdir=infra/compute output -raw server_public_ip)
API_FQDN=$(terraform -chdir=infra/dns output -raw k8s_api_fqdn)
ssh ubuntu@$SERVER_IP "sudo cat /etc/rancher/k3s/k3s.yaml" \
  | sed "s|https://127.0.0.1:6443|https://${API_FQDN}:6443|" \
  > ~/.kube/zing-lab
chmod 600 ~/.kube/zing-lab
```

After a fresh server boot, k3s takes ~60–90s to write `k3s.yaml`.


## 3. TLS SAN on the k3s API cert

The server is bootstrapped with two SANs (`infra/compute/server.tf` user-data):

- `--tls-san "$PUBLIC_IP"` — the current public IP, pulled from IMDS at install time.
- `--tls-san "k8s.<domain>"` — the stable DNS name, read from the `dns` stack (`k8s_api_fqdn`).

The DNS name is the one to use in kubeconfigs: the `compute` stack maintains the `k8s.<domain>` A record (TTL 60s) pointing at the server, so when the server is replaced the record updates and the new cert already trusts the same name — no kubeconfig changes needed. If the cert doesn't include the address you're connecting to, kubectl rejects the connection.

**Dropping the IP SAN**

The IP SAN is only there for the brief window before DNS propagates on a fresh build. Once you're connecting via `k8s.<domain>`, you can remove the `--tls-san "$PUBLIC_IP"` line and `terraform apply` (this replaces the server). Optional — leaving it in is harmless.


## 4. Platform Helm chart versions (Flux-managed)

The platform HelmReleases under `gitops/infrastructure/controllers/` pin exact chart versions so a Flux reconcile never silently upgrades them. Bumping is a deliberate Git change.

| Component     | File                  | Current chart |
|---------------|-----------------------|---------------|
| cert-manager       | `cert-manager.yaml`        | `v1.20.2`     |
| Envoy Gateway      | `envoy-gateway.yaml`       | `1.8.0`       |
| external-dns       | `external-dns.yaml`        | `1.16.1`      |
| cluster-autoscaler | `cluster-autoscaler.yaml`  | `9.46.6`      |

To upgrade one:

1. Check the chart's release notes for breaking changes / CRD updates.
2. Bump the `version:` field in the HelmRelease, commit, and push to `main`.
3. Flux reconciles within ~1m. Watch it land:
```bash
kubectl get helmreleases -A -w
```
4. If it goes `False`, inspect and (if needed) roll back by reverting the commit:
```bash
kubectl describe helmrelease <name> -n <ns>
```

Find the latest chart versions with `helm search repo` (cert-manager: `https://charts.jetstack.io`) or the chart's GitHub releases (Envoy Gateway: `oci://docker.io/envoyproxy/gateway-helm`).

## 5. Flux version

Flux itself is bootstrapped by `infra/cluster` (currently **v2.8.8**), not by the GitOps tree. To upgrade, bump the `fluxcd/flux` provider constraint in `infra/cluster/main.tf`, then re-run the bootstrap (it's idempotent):

```bash
cd infra/cluster
AWS_PROFILE=zing terraform init -upgrade
AWS_PROFILE=zing terraform apply   # re-commits updated flux-system/ component manifests
```

This re-writes `gitops/clusters/lab/flux-system/` and pushes — `git pull` afterward.

## 6. TLS certificate renewal & monitoring

cert-manager renews the Gateway's `zingdev-wildcard-tls` cert automatically at ~2/3 of its lifetime (~30 days before expiry for a 90-day Let's Encrypt cert): it re-runs the DNS-01 challenge via the node role, rewrites the Secret, and Envoy reloads it with no restart. No manual step under normal operation.

The ACME issuers (`configs/cluster-issuer.yaml`) intentionally have **no contact email**, so Let's Encrypt sends **no expiry warnings**. Renewal is reliable, but a silent failure (e.g. Route53 perms changed, IMDS access broken, ACME account key lost) would otherwise go unnoticed until the cert lapses. Cover that with monitoring rather than email:

- Once the observability stack is up, alert on cert-manager's metric `certmanager_certificate_expiration_timestamp_seconds` — fire when expiry is under ~15 days (renewal should have happened by then).
- Manual spot-check any time:
```bash
kubectl get certificate -A          # READY should be True; check the renewal time
kubectl describe certificate zingdev-wildcard-tls -n envoy-gateway-system
```
- If a renewal is stuck, inspect the chain: `kubectl get certificaterequest,order,challenge -n envoy-gateway-system` and `kubectl logs -n cert-manager deploy/cert-manager`.

**Switching staging ↔ production:** the active issuer is set by the `cert-manager.io/cluster-issuer` annotation on the Gateway (`configs/gateway.yaml`). After changing it, force a clean re-issue:
```bash
kubectl delete certificate,secret zingdev-wildcard-tls -n envoy-gateway-system
```
