# Maintenance

Operational reference for recurring maintenance points across the homelab infra. Each section answers: *when does this need updating?* and *what's the exact procedure?*

---

## Home IP changes (SSH + kubectl access)

The networking stack allowlists a single home IP (`var.ssh_cidr`) for both SSH (port 22) and the k3s API (port 6443). When the ISP rotates the IP, both stop working.

**Symptoms**

- SSH to the server times out or hangs.
- `kubectl` against the server's public IP times out.

**Procedure**

1. Find your new public IP:
   ```
   curl -s https://api.ipify.org
   ```
2. Edit `infra/networking/terraform.tfvars`:
   ```
   ssh_cidr = "<new-ip>/32"
   ```
3. Apply:
   ```
   cd infra/networking
   terraform apply
   ```
4. Verify:
   ```
   ssh ubuntu@<server-public-ip>
   kubectl get nodes
   ```

Only the networking stack needs re-applying. No compute changes, no server rebuild.

---

## TLS SAN on the k3s API cert

The server is bootstrapped with `--tls-san <public-ip>` so kubeconfigs can hit the public IP without TLS verification errors. The SAN is pulled from IMDS at install time. If the cert doesn't include the address you're connecting to, kubectl rejects the connection.

**When this matters**

- Server is replaced and gets a new public IP (kubeconfig must be updated, but the cert self-heals because user-data re-fetches the IP).
- You want to access the cluster via a stable DNS name instead of a raw IP.

**Server replacement only (IP changed, no DNS yet)**

No code change needed — user-data refetches the public IP at boot and bakes it into the new cert. Just update the `server:` URL in your local kubeconfig to the new public IP.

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
   Keep both during cutover so old kubeconfigs don't break.
3. `terraform apply` in `infra/compute`. The server will be replaced; the new cert includes the DNS name.
4. Update local kubeconfig to use the DNS name as the server URL.
5. Once migrated, drop the IP SAN.

Long-term, DNS-based SAN is what you want — it survives IP churn and is portable to any provider.

---
