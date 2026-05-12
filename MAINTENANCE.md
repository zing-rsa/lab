# Maintenance

Operational reference for recurring maintenance points across the homelab infra. Each section answers: *when does this need updating?* and *what's the exact procedure?*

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

## 2. TLS SAN on the k3s API cert

The server is bootstrapped with `--tls-san <public-ip>` so kubeconfigs can hit the public IP without TLS verification errors. The SAN is pulled from IMDS at install time. If the cert doesn't include the address you're connecting to, kubectl rejects the connection.

**Switching to DNS-based SAN (recommended once Route53 is in place)**

1. Create a Route53 A record pointing at the server (e.g. `k8s.<domain>` → server public IP).
2. Edit `infra/compute/server.tf`, in the user-data, replace:
```
--tls-san "$PUBLIC_IP"
```
with:
```
--tls-san "$PUBLIC_IP" --tls-san "k8s.<domain>"
```
- Keep both during cutover so old kubeconfigs don't break.
3. `terraform apply` in `infra/compute`. The server will be replaced; the new cert includes the DNS name.
4. Update local kubeconfig to use the DNS name as the server URL.
5. Once migrated, drop the IP SAN.

Long-term, DNS-based SAN is what you want — it survives IP churn and is portable to any provider.
