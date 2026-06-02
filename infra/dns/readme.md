# DNS

Creates the Route53 public hosted zone for `zingdev.xyz` and exports the
canonical names other stacks depend on.

## Why this exists

The domain is registered at **GoDaddy**, but DNS records are managed as code
in AWS. Route53 is the authoritative nameserver; GoDaddy only holds the
delegation. This keeps DNS in Terraform and lets records (like the k3s API
endpoint) track infrastructure that changes IP over time.

DNS is inherently provider-specific bootstrapping — see the portability note in
the root `README.md`.

## One-time delegation (GoDaddy)

1. Apply this module:
   ```bash
   cd infra/dns
   terraform init
   terraform apply
   ```
2. Read the AWS nameservers:
   ```bash
   terraform output name_servers
   ```
3. In GoDaddy → the domain → **Nameservers** → "Change" → "Enter my own
   nameservers (advanced)", add **all four** values. The form shows two rows by
   default; use "Add Nameserver" to add the third and fourth. Propagation can
   take minutes to a couple of hours.
4. Verify delegation:
   ```bash
   dig NS zingdev.xyz +short
   ```
   It should return the AWS nameservers.

After this, the `compute` stack creates the `k8s.zingdev.xyz` A record and
bakes the name into the k3s API TLS cert (see `MAINTENANCE.md`).

## Apply order

`networking` → **`dns`** → `compute`. The compute stack reads this module's
remote state for the zone ID and the API hostname.
