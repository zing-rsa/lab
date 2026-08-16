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
- hcloud cloud-controller-manager: check for a newer chart release and bump the pin.
- cluster-autoscaler: check for a newer chart release and bump the pin.
- hcloud CSI driver: check for a newer chart release and bump the HelmRelease pin.
- Flux: check for a new flux2 release and bump the flux provider pin.
- Envoy Gateway: check for a newer chart release and bump the HelmRelease pin.
- cert-manager: check for a newer chart release and bump the HelmRelease pin.
- external-dns: check for a newer chart release and bump the HelmRelease pin.
- kube-prometheus-stack: check for a newer chart release and bump the HelmRelease pin (read
  release notes for CRD/values changes before crossing a major).
- Loki / Tempo / Alloy: check for newer chart releases and bump the HelmRelease pins (read
  release notes for values-schema changes before crossing a major — Loki especially).
- CloudNativePG operator: check for a newer chart release and bump the HelmRelease pin (read
  release notes for CRD/values changes before crossing a major).
- OpenBao: check for a newer chart release and bump the HelmRelease pin (read release notes for
  an OpenBao binary version bump before crossing a major; confirm static-seal and self-init
  behaviour is unchanged).
- External Secrets Operator: check for a newer chart release and bump the HelmRelease pin (read
  release notes for CRD/API changes before crossing a major).
- Postgres image: check whether the pinned `imageName` minor is behind and bump it (a minor is
  a rolling restart). A major upgrade is a deliberate, manual operation — never silent.

Yearly
- Base image (Ubuntu LTS) release/EOL review; plan rebuild onto a newer LTS if needed.
- Gateway API CRDs (bundled with the Envoy Gateway chart): review the supported API
  version when bumping Envoy Gateway.
- Re-read the design notes in `iac/hetzner/cluster/README.md` and `gitops/README.md` (the
  Terraform/GitOps boundary) and reconcile any drift.

## Tracked resources

### hcloud Terraform provider
- Current version: 1.65.0 (pinned `~> 1.65`)
- Configured: 2026-06-14
- Check by: 2026-07-14 (monthly)
- Runbook: compare against
  https://github.com/hetznercloud/terraform-provider-hcloud/releases. Bump the
  `version` in `iac/hetzner/network/backend.tf`, run `terraform init -upgrade`,
  then `terraform plan` to confirm no unexpected diffs.

### Node base image (Ubuntu)
- Current version: ubuntu-24.04 (LTS, standard support to ~2029-04)
- Used by: bastion (`iac/hetzner/network/variables.tf`, `bastion_image`) and all k3s
  nodes (`iac/hetzner/compute/variables.tf`, `image`).
- Configured: 2026-06-14
- Check by: 2027-06-14 (yearly)
- Runbook: nodes are cloud-init reproducible. To move to a newer LTS, update the variable
  and recreate the server (`terraform apply -replace=<resource>`). The bastion gets a new
  public IP on recreate — update known_hosts and re-verify NAT. Recreate k3s servers one
  at a time so etcd quorum holds.
- Gotcha (bastion): dual-homed (public eth0 + private enp7s0) and the Ubuntu image does
  NOT auto-configure the secondary private NIC at boot. Handled by the netplan file in
  `iac/hetzner/network/cloud-init/bastion.yaml`. If you change the image/instance type
  and the private NIC comes up DOWN, that file is the place to look.
- Gotcha (nodes): Hetzner gives private-only nodes their IP but NO default route and NO
  working DNS. Both are set explicitly in the netplan written by the node cloud-init —
  control-plane nodes in `iac/hetzner/compute/cloud-init/server.yaml.tftpl`, autoscaled
  workers in `iac/hetzner/cluster/cloud-init/autoscaler-agent.yaml.tftpl`: default via the
  network gateway 10.0.0.1 (forwards to the bastion NAT per the 0.0.0.0/0 network route) and
  public resolvers 1.1.1.1 / 8.8.8.8. Symptom if broken: cloud-init k3s install fails with
  "Could not resolve host get.k3s.io".

### k3s
- Current version: v1.35.5+k3s1 (pinned via `k3s_version` in
  `iac/hetzner/compute/variables.tf`)
- Configured: 2026-06-14
- Check by: 2026-07-14 (monthly)
- Runbook: bump `k3s_version` to the new stable. New nodes pick it up via cloud-init.
  To upgrade existing nodes, either re-run the install script on each node with the new
  `INSTALL_K3S_VERSION`, or adopt the system-upgrade-controller later. Always upgrade
  control-plane nodes one at a time (etcd quorum), servers before agents.
- Control-plane taint: servers install with `--node-taint CriticalAddonsOnly=true:NoExecute`
  (see `cloud-init/server.yaml.tftpl`) to keep normal workloads off the control-plane. This
  only applies at node registration — control-plane nodes created before this was added
  must be tainted live (`kubectl taint node <cp> CriticalAddonsOnly=true:NoExecute`) or
  recreated one at a time with `terraform apply -replace`.
- The control plane is NOT fully dedicated: the node-lifecycle controllers tolerate the taint
  and run there as the always-on home they need (there is no static worker). These are k3s's
  bundled CoreDNS, the hcloud CCM (tolerates it by chart default), and the cluster-autoscaler
  (explicit toleration in `iac/hetzner/cluster/autoscaler.tf`). Everything else stays pending
  until the autoscaler provisions a (non-tainted) worker. If new infra ever needs to run
  before the first worker exists, give it a `CriticalAddonsOnly` toleration too.

### hcloud cloud-controller-manager (CCM)
- Current version: chart/app 1.32.0 (pinned `ccm_chart_version` in
  `iac/hetzner/cluster/variables.tf`)
- Deployed by: `iac/hetzner/cluster` (Helm release `hccm` in `kube-system`).
- Configured: 2026-06-15
- Check by: 2026-07-15 (monthly)
- Purpose: clears the `uninitialized` node taint, sets providerIDs/addresses, and
  (later) provisions the ingress LoadBalancer. Runs with `networking.enabled=false`
  plus an injected `HCLOUD_NETWORK` env so it reports private-only nodes' private IPs
  without the route controller (flannel owns pod networking) or a node-CIDR conflict
  with k3s.
- Runbook: compare against
  https://github.com/hetznercloud/hcloud-cloud-controller-manager/releases. Bump
  `ccm_chart_version`, then re-apply the cluster stack (tunnel open):
  `terraform -chdir=iac/hetzner/cluster apply`.
- Gotcha: the cluster stack's kubernetes/helm providers reach the API over the SSH
  tunnel only. Before any plan/apply: fetch `~/.kube/zing-lab` and open
  `ssh -J root@<bastion> -L 6443:127.0.0.1:6443 -N root@<cp-0>`.

### cluster-autoscaler
- Current version: chart 9.57.0 (pinned `autoscaler_chart_version` in
  `iac/hetzner/cluster/variables.tf`)
- Deployed by: `iac/hetzner/cluster` (Helm release `cluster-autoscaler` in `kube-system`),
  chart repo https://kubernetes.github.io/autoscaler, hcloud cloud provider.
- Configured: 2026-06-24
- Check by: 2026-07-24 (monthly)
- Purpose: owns every worker node (there are no static workers). Scales a single pool
  (`autoscaled`) from `autoscaler_min` (default 1, a warm worker) to `autoscaler_max`
  (default 3) under scheduling pressure. New nodes are private-only, attached to the cluster
  network, and join via `cloud-init/autoscaler-agent.yaml.tftpl` (DHCP, no static node-ip).
  Bakes the k3s join token/endpoint/version from the compute stack's state (`data.tf`).
- Stateful note: all workers are autoscaled, so stateful pods (CNPG Postgres, the Prometheus/
  Loki/Tempo TSDBs) live on nodes that can scale down. We accept the churn — Hetzner CSI
  volumes reattach to the replacement node; expect brief restarts on scale-down. `min>=1`
  keeps one node warm, which limits how often this happens.
- Scheduling: PINNED to the control plane (nodeSelector on `node-role.kubernetes.io/control-plane`
  + a `CriticalAddonsOnly` toleration in `autoscaler.tf`, since the chart has no default
  tolerations). The CP nodes are the only stable, non-ephemeral nodes, so the controller that
  recovers the cluster must not ride an autoscaled worker that can scale down or die — a
  toleration alone would let the scheduler place it on a worker. Pinning also lets it bootstrap
  the first worker from zero. The CCM and CoreDNS already tolerate the taint (not pinned, but
  they fall back to the CP the same way).
- Runbook: compare against
  https://github.com/kubernetes/autoscaler/releases (tag `cluster-autoscaler-chart-*`). Bump
  `autoscaler_chart_version`, then re-apply the cluster stack (tunnel open):
  `terraform -chdir=iac/hetzner/cluster apply`. Match the autoscaler's hcloud provider version
  against the k3s/Kubernetes version when crossing a major.
- Gotcha: changing the autoscaler-agent cloud-init only affects nodes created AFTER the
  change — existing autoscaled nodes are not recreated. Drain/delete a node to roll it.

### hcloud CSI driver
- Current version: chart/app 2.21.2 (pinned in
  `gitops/infrastructure/providers/hetzner/helmrelease.yaml`)
- Deployed by: Flux (HelmRelease `hcloud-csi` in `kube-system`), chart repo
  https://charts.hetzner.cloud. Reconciled by the `infra-providers` Kustomization, which
  runs (wait:true) before `infra-controllers` because it supplies the default StorageClass.
- Configured: 2026-06-15 (moved from Terraform to gitops 2026-06-23)
- Check by: 2026-07-15 (monthly)
- Purpose: dynamic PersistentVolumes backed by Hetzner Cloud Volumes. Provides the
  default StorageClass `hcloud-volumes` (reclaimPolicy Delete). Reuses the kube-system
  `hcloud` secret (token key), which is still Terraform-owned secret-zero in
  `iac/hetzner/cluster` — the CSI HelmRelease references it by name (chart default).
- Runbook: compare against https://github.com/hetznercloud/csi-driver/releases. Bump the
  HelmRelease `version`, commit to `main`; Flux reconciles. No tunnel/terraform needed.
- Note: provider-coupled but reconcilable, so it lives in gitops under
  `infrastructure/providers/hetzner/` — the isolated, swappable provider layer. The CCM
  stays in Terraform because it is a pre-Flux concern (clears the uninitialized taint).

### Flux (GitOps)
- Current version: flux 2.8.8 via the `fluxcd/flux` provider pinned `~> 1.8`
  (`iac/hetzner/cluster/backend.tf`). `flux_bootstrap_git` uses `embedded_manifests`,
  so the Flux version follows the provider pin (provider 1.8.x bundles flux 2.8.x).
- Deployed by: `iac/hetzner/cluster` (`flux_bootstrap_git`), reconciling the repo's
  `gitops/` tree on `main`. Flux components live in `gitops/flux-system`.
- Configured: 2026-06-15
- Check by: 2026-07-15 (monthly)
- Runbook: check https://github.com/fluxcd/flux2/releases. Bump the flux provider pin
  to the version bundling the desired flux release, `terraform init -upgrade`, then
  `terraform apply` (tunnel open). Verify with `flux check` / `flux get kustomizations`.

### Bootstrap secrets (secret-zero)
- Items: kube-system `hcloud` (Hetzner API token) plus `openbao-init` in the openbao namespace
  (static seal key + admin password, both generated by Terraform via `random_bytes`/
  `random_password`), all managed by `iac/hetzner/cluster`. Plus the Flux SSH deploy key —
  registered on the repo OUT OF BAND (not Terraform-managed); its private half is supplied to
  the flux provider via `TF_VAR_lab_flux_ssh_private_key` and Flux stores it in-cluster as
  `flux-system`. The Cloudflare token is NO LONGER here — it lives in OpenBao (see below).
- Configured: 2026-06-15 (Flux auth moved off a GitHub PAT to an out-of-band deploy key
  2026-06-23 — removed the `github` and `tls` providers and `GITHUB_TOKEN`; Cloudflare token
  moved out of Terraform into OpenBao 2026-06-28)
- Check by: yearly (or on provider rotation policy)
- Runbook: to rotate the hcloud token, create the new token at Hetzner, update `TF_VAR_hcloud_token`,
  and `terraform apply`. (Cloudflare token rotation is now a `bao kv put` — see the OpenBao entry.)
  To rotate the Flux deploy key:
  ssh-keygen a new pair, add the public half as a WRITE deploy key on the repo (UI or
  `gh repo deploy-key add … --allow-write`), update `TF_VAR_lab_flux_ssh_private_key`, and
  `terraform apply` (the flux provider updates the in-cluster secret); then delete the old
  deploy key in GitHub. These stay outside OpenBao by necessity (they bootstrap the platform
  OpenBao runs on — including its own seal key).

### Terraform kubernetes / helm / flux providers
- Current versions: kubernetes `~> 2.31`, helm `~> 2.17`, flux `~> 1.8`
  (`iac/hetzner/cluster/backend.tf`). The `github` and `tls` providers were removed
  2026-06-23 when Flux auth moved to an out-of-band SSH deploy key.
- Configured: 2026-06-15
- Check by: 2026-07-15 (monthly)
- Runbook: bump the pins, `terraform init -upgrade`, then `terraform plan` (tunnel
  open) to confirm no unexpected diffs. Note: helm provider 3.x changes the nested
  `kubernetes {}` block syntax in `providers.tf` — read its upgrade guide before
  crossing that major.

### Envoy Gateway (ingress, Gateway API)
- Current version: chart/app v1.8.1 (pinned in
  `gitops/infrastructure/controllers/envoy-gateway/helmrelease.yaml`)
- Deployed by: Flux (HelmRelease `envoy-gateway` in `envoy-gateway-system`), OCI chart
  `oci://docker.io/envoyproxy/gateway-helm`.
- Configured: 2026-06-15
- Check by: 2026-07-15 (monthly)
- Purpose: Gateway API implementation. The chart also bundles the upstream Gateway API
  CRDs. The shared Gateway `main` (`gitops/infrastructure/configs/gateway.yaml`) makes the
  CCM provision the Hetzner ingress LB and terminates per-env TLS (`*.dev/uat/prod`).
- Runbook: compare against https://github.com/envoyproxy/gateway/releases. Bump the
  `version` in the HelmRelease, commit to `main`; Flux reconciles. Re-check the bundled
  Gateway API CRD version on major bumps.
- Hetzner LB: the ingress LoadBalancer is the envoy Service Envoy Gateway generates. It
  carries NO provider-specific annotations — the CCM applies its cluster-wide defaults
  `HCLOUD_LOAD_BALANCERS_LOCATION` (nbg1) and `HCLOUD_LOAD_BALANCERS_USE_PRIVATE_IP` (true,
  nodes are private-only), set in `iac/hetzner/cluster/ccm.tf`. This keeps the gitops tree
  provider-neutral. If the LB stops provisioning or can't reach targets, check those CCM env
  values and the CCM logs. A per-Service annotation on the envoy Service overrides the
  defaults if a one-off is ever needed.

### cert-manager
- Current version: chart/app 1.20.2 (pinned in
  `gitops/infrastructure/controllers/cert-manager/helmrelease.yaml`)
- Deployed by: Flux (HelmRelease `cert-manager` in the `cert-manager` namespace, declared in
  `controllers/cert-manager/namespace.yaml`), chart repo https://charts.jetstack.io. CRDs
  installed via `crds.enabled`.
- Configured: 2026-06-15
- Check by: 2026-07-15 (monthly)
- Purpose: issues the per-env wildcard certs (`*.dev/uat/prod.zingdev.xyz`) via DNS-01
  (Cloudflare). ClusterIssuers `letsencrypt-staging` / `letsencrypt-prod` live in
  `gitops/infrastructure/configs/cluster-issuers.yaml`. The DNS-01 solver reads the
  `cloudflare-api-token` secret that ESO syncs from OpenBao (`secret/cloudflare`) into the
  cert-manager namespace.
- Runbook: compare against https://github.com/cert-manager/cert-manager/releases. Bump the
  HelmRelease `version`, commit to `main`. Read the release notes before crossing a minor
  for CRD/API changes.
- Note: certs currently issue against Let's Encrypt staging. To go live, switch the
  Certificates' `issuerRef.name` to `letsencrypt-prod` in
  `gitops/infrastructure/configs/certificates.yaml` and delete the old staging secrets.
- Migration note (one-time, 2026-06-28): the `cert-manager` namespace moved from Terraform to
  this `namespace.yaml`. On a cluster that predates the move, `terraform state rm
  kubernetes_namespace.cert_manager` first (in `iac/hetzner/cluster`) so the next `apply` does
  not delete the live namespace; Flux then adopts it. From-scratch builds need no action.

### external-dns
- Current version: chart 1.21.1 / app 0.21.0 (pinned in
  `gitops/infrastructure/controllers/external-dns/helmrelease.yaml`)
- Deployed by: Flux (HelmRelease `external-dns` in the `external-dns` namespace, declared in
  `controllers/external-dns/namespace.yaml`), chart repo https://kubernetes-sigs.github.io/external-dns/.
- Configured: 2026-06-15
- Check by: 2026-07-15 (monthly)
- Purpose: syncs Cloudflare DNS records from Gateway API HTTPRoutes (source
  `gateway-httproute`) pointing at the Gateway LB. Scoped to `zingdev.xyz`,
  `txtOwnerId=zing-lab`, `policy=sync`. Reads CF token from the `cloudflare-api-token` secret
  (key `api-token`) that ESO syncs from OpenBao (`secret/cloudflare`) via the co-located
  `cloudflare-secret.yaml` ExternalSecret — the pod stays pending until that secret exists (ESO
  and the store are up from the infra-secrets foundation, so it resolves once the token is seeded).
- Runbook: compare against https://github.com/kubernetes-sigs/external-dns/releases (Helm
  chart tag `external-dns-helm-chart-*`). Bump the HelmRelease `version`, commit to `main`.
- Migration note (one-time, 2026-06-28): the `external-dns` namespace moved from Terraform to
  this `namespace.yaml`. On a cluster that predates the move, `terraform state rm
  kubernetes_namespace.external_dns` first (in `iac/hetzner/cluster`) so the next `apply` does
  not delete the live namespace; Flux then adopts it. From-scratch builds need no action.

### kube-prometheus-stack (observability: metrics, alerting, Grafana)
- Current version: chart 86.2.3 (pinned in
  `gitops/infrastructure/controllers/observability/kube-prometheus-stack.yaml`)
- Deployed by: Flux (HelmRelease `kube-prometheus-stack` in the `observability` namespace),
  chart repo https://prometheus-community.github.io/helm-charts.
- Configured: 2026-06-16
- Check by: 2026-07-16 (monthly)
- Purpose: single-binary metrics core — Prometheus (1 replica, 15d retention on a 20Gi PVC
  off the default StorageClass), Alertmanager, Grafana (stateless), node-exporter,
  kube-state-metrics and the Prometheus Operator. Grafana is served at
  `grafana.infra.zingdev.xyz` via the `infra-https` Gateway listener.
- Grafana admin: password is chart-generated into the secret `kube-prometheus-stack-grafana`
  in `observability`. Retrieve: `kubectl -n observability get secret kube-prometheus-stack-grafana
  -o jsonpath='{.data.admin-password}' | base64 -d`. Candidate to source from OpenBao via ESO.
- k3s note: the `kubeControllerManager`/`kubeScheduler`/`kubeProxy`/`kubeEtcd` scrape jobs are
  disabled — k3s does not expose those component metrics endpoints, so leaving them on creates
  permanently-down targets. Re-evaluate if a future k3s exposes them.
- Runbook: compare against
  https://github.com/prometheus-community/helm-charts/releases (tag `kube-prometheus-stack-*`).
  Bump the HelmRelease `version`, commit to `main`; Flux reconciles. Read release notes for CRD
  and values-schema changes before crossing a major (CRDs are managed by the release via
  install/upgrade `crds: CreateReplace`).

### Loki (observability: logs)
- Current version: chart 7.0.0 (pinned in
  `gitops/infrastructure/controllers/observability/loki.yaml`)
- Deployed by: Flux (HelmRelease `loki` in `observability`), chart repo
  https://grafana.github.io/helm-charts.
- Configured: 2026-06-16
- Check by: 2026-07-16 (monthly)
- Purpose: single-binary logs backend — `deploymentMode: SingleBinary`, 1 replica, filesystem
  storage on a 10Gi PVC (default StorageClass), 7-day compactor-enforced retention,
  `auth_enabled: false` (single tenant). Alloy pushes to it; Grafana reads via the Loki
  datasource. The chart's memcached caches (chunksCache/resultsCache), nginx gateway and
  canary are disabled — they default ON and are sized for HA, not a lab.
- Runbook: compare against https://github.com/grafana/loki/releases (Helm chart tag
  `helm-loki-*`). Bump the HelmRelease `version`, commit to `main`. Loki chart majors change
  the values schema — read release notes and re-check the SingleBinary keys before crossing one.

### Tempo (observability: traces)
- Current version: chart 1.24.4 (pinned in
  `gitops/infrastructure/controllers/observability/tempo.yaml`)
- Deployed by: Flux (HelmRelease `tempo` in `observability`), chart repo
  https://grafana.github.io/helm-charts.
- Configured: 2026-06-16
- Check by: 2026-07-16 (monthly)
- Purpose: monolithic traces backend — local filesystem storage on a 10Gi PVC, 7-day
  retention, OTLP gRPC/HTTP receivers only. Alloy forwards traces over OTLP gRPC (port 4317);
  Grafana reads via the Tempo datasource (port 3200). The metrics-generator is off (needs a
  Prometheus remote-write target — wire later).
- Runbook: compare against https://github.com/grafana/helm-charts/releases (tag `tempo-*`).
  Bump the HelmRelease `version`, commit to `main`.

### Alloy (observability: collector)
- Current version: chart 1.10.0 (pinned in
  `gitops/infrastructure/controllers/observability/alloy.yaml`)
- Deployed by: Flux (HelmRelease `alloy` in `observability`), chart repo
  https://grafana.github.io/helm-charts.
- Configured: 2026-06-16
- Check by: 2026-07-16 (monthly)
- Purpose: DaemonSet collector. Tails pod logs from `/var/log/pods` (host mount) and pushes to
  Loki; receives OTLP traces (4317/4318) and forwards to Tempo. Tolerates the control-plane
  taint so CP-node logs are captured. Config is the inline Alloy file in
  `alloy.configMap.content`.
- Runbook: compare against https://github.com/grafana/alloy/releases (Helm chart tag
  `alloy-*`). Bump the HelmRelease `version`, commit to `main`. If the log path or labels
  change, the relabel rule building `__path__` is the place to look. The Alloy config syntax
  can change across majors — re-check the components on a major bump.

### CloudNativePG (in-cluster Postgres)
- Current version: operator chart 0.28.3 (appVersion 1.29.1), pinned in
  `gitops/infrastructure/controllers/cnpg/helmrelease.yaml`. Postgres image pinned to
  `ghcr.io/cloudnative-pg/postgresql:17.6` in the Cluster CRs.
- Deployed by: Flux. Operator (HelmRelease `cloudnative-pg` in `cnpg-system`, cluster-scoped,
  installs the postgresql.cnpg.io CRDs). Postgres Clusters are CRs in `infra-configs`
  (`gitops/infrastructure/configs/postgres/`), applied after the operator is Ready.
- Configured: 2026-06-18
- Check by: 2026-07-18 (monthly)
- Purpose: per-env in-cluster Postgres (one Cluster per env namespace). `dev` and `prod` — a
  single instance each on a 5Gi `hcloud-volumes` PVC. Each app gets its own managed role + database
  (e.g. `portfolio`). PodMonitor enabled so kube-prometheus-stack scrapes DB metrics.
- uat note: not deployed — the SDLC skips uat (dev promotes straight to prod), so an idle uat
  cluster would just leave a Pending pod. Re-add on demand: copy `dev.yaml`, set `namespace: uat`,
  and add it to `postgres/kustomization.yaml`.
- Runbook: compare the chart against https://github.com/cloudnative-pg/charts/releases and the
  operator/Postgres support matrix at https://cloudnative-pg.io. Bump the HelmRelease `version`,
  commit to `main`; Flux reconciles. Postgres minor bumps: edit `imageName` in the Cluster CR
  (rolling restart). Postgres major upgrades are manual (declarative offline/online upgrade) —
  read the CNPG docs first.
- DEFERRED (follow-up): automated backups. No WAL archiving / PITR is configured yet. When
  ready, wire Barman Cloud (`.spec.backup.barmanObjectStore`) to an S3 bucket (the existing AWS
  account is the natural home), add the bucket + scoped IAM creds, and store them as an
  in-cluster Secret (OpenBao via ESO later). Until then, dev Postgres data survives pod restarts
  (PVC) but has no off-cluster backup.
- Secrets note: DB credentials are operator-generated in-cluster Secrets for now. Candidate to
  source from OpenBao via ESO.
- Gotcha (managed role passwordSecret): CNPG only applies a role's password when the referenced
  Secret is type `kubernetes.io/basic-auth`. An `Opaque` secret (ESO's default without a
  `target.template.type`) is silently ignored — the role is created with NO password and login
  fails with "no password assigned", while CNPG still reports the role `reconciled`. App
  ExternalSecrets feeding a `passwordSecret` must set `template.type: kubernetes.io/basic-auth`
  (see `docs/deploying-an-app.md`). A Secret's `type` is immutable, so converting an existing
  Opaque one means deleting it so ESO recreates it.
- Gotcha (role password rotation): CNPG only watches password Secrets carrying the label
  `cnpg.io/reload: "true"`. Without it a rotated password is NEVER applied to the role until the
  Cluster is otherwise reconciled — the app ExternalSecret feeding a `passwordSecret` MUST set that
  label (via `target.template.metadata.labels`). Even with the label, reconcile is edge-triggered on
  the k8s Secret, not the OpenBao value: rotate with `bao kv patch`, then force ESO
  (`kubectl -n <env> annotate externalsecret <name> force-sync="$(date +%s)" --overwrite`) or delete
  the Secret so ESO rebuilds it. Generate the password URL-safe (hex/alphanumeric) — a `+`/`/` from
  `openssl rand -base64` corrupts a `DATABASE_URL`. Full runbook: `docs/deploying-an-app.md`.

### OpenBao (secrets management)
- Current version: chart 0.28.4 (app OpenBao v2.5.5), pinned in
  `gitops/infrastructure/secrets/openbao/helmrelease.yaml`.
- Deployed by: Flux (HelmRelease `openbao` in the `openbao` namespace), chart repo
  https://openbao.github.io/openbao-helm.
- Configured: 2026-06-27
- Check by: 2026-07-27 (monthly)
- Purpose: single-node OpenBao on integrated Raft storage (1Gi PVC off the default StorageClass).
  Source of truth for application/platform secrets; the External Secrets Operator syncs OpenBao
  paths into native k8s Secrets. No ingress — reached via port-forward.
- Placement: pinned to the control-plane (nodeSelector `node-role.kubernetes.io/control-plane`
  + `CriticalAddonsOnly` toleration), mirroring the cluster-autoscaler — the CP nodes are the only
  stable, non-ephemeral nodes for a single-replica Raft store.
- Auto-unseal (static seal): the `seal "static"` stanza reads a 32-byte AES-256 key from
  `BAO_SEAL_KEY`, injected from the Terraform-owned `openbao-init` secret (`seal-key`). OpenBao
  unseals itself on every start — no Shamir keys, no manual step. Tradeoff: the seal key lives
  beside the data (in the k8s secret and in remote Terraform state), so anyone with both the key
  and the Raft volume can decrypt OpenBao — weaker than a KMS/HSM-backed seal where the key never
  leaves the KMS. Accepted for a lab; AWS KMS (the existing AWS account) is the upgrade path for a
  separated root of trust. Static seal supports n-1 -> n rotation via `previous_key`/`current_key`.
- Self-init: the `initialize "platform"` stanza runs once on first start (requires auto-unseal)
  and configures everything declaratively — kv-v2 at `secret/`, the Kubernetes auth method, the
  `external-secrets` read policy + role (bound to SA `external-secrets/external-secrets`), and a
  break-glass `admin` userpass account. The root token is used internally and revoked, never
  returned. No recovery keys are generated initially.
- Gotcha (self-init env values): request `data` fields do NOT resolve `env://` strings — that
  scheme works only in the `seal` stanza. To source a value from an env var inside an `initialize`
  request, use an eval object (`{ eval_type = "string", eval_source = "env", env_var = "...",
  require_present = true }`); this is how the `admin` password is injected (OpenBao self-init env/
  file sourcing, 2.4.0+). A plain `env://` string is stored literally / fails silently.
- Gotcha (changing the stanza): `initialize` runs ONCE, only on an uninitialized server. Editing
  it on a running OpenBao has no effect — you must wipe Raft and let it re-init (see re-init runbook).
- disableWait: the HelmRelease sets `install.disableWait`/`upgrade.disableWait` so a Helm-level
  wait on the pod cannot hang the release itself. The readiness signal for the `infra-secrets`
  layer is instead the ESO `ClusterSecretStore` (which needs OpenBao up). Critical path: it gates
  `infra-controllers`, so OpenBao IS on the bootstrap critical path now that external-dns sources
  its Cloudflare token through ESO — if OpenBao does not come up, the platform waits. (The
  Cloudflare ExternalSecrets themselves live with their consumers in `infra-controllers`.)
- Bring-up (from scratch): Terraform creates the `openbao-init` secret-zero (`iac/hetzner/cluster`);
  Flux deploys OpenBao, which auto-unseals and self-initializes; ESO then authenticates via
  Kubernetes auth. Verify: `kubectl -n openbao exec -it openbao-0 -- bao status` (Sealed=false,
  Initialized=true). ONE manual step: seed the Cloudflare token (next bullet) — until then the
  Cloudflare ExternalSecrets stay NotReady and `infra-secrets` (so the whole platform) waits.
- Cloudflare token (seeded secret): `kubectl -n openbao exec -it openbao-0 -- \
  bao kv put secret/cloudflare api-token=<cloudflare-token>` (Zone:Read + DNS:Edit). ESO syncs it
  into the cert-manager and external-dns namespaces via the `cloudflare-secret.yaml` ExternalSecret
  in each of `gitops/infrastructure/controllers/{cert-manager,external-dns}/`. To rotate: create a
  new token at Cloudflare, re-run the same `bao kv put`, delete the old token.
- Admin login (break-glass): the self-init root token is revoked, so use the `admin` userpass
  account. Password: `terraform -chdir=iac/hetzner/cluster output -raw openbao_admin_password`
  (or read `admin-password` from the `openbao-init` secret). `bao login -method=userpass username=admin`.
- Add a secret (so ESO can sync it): `kubectl -n openbao exec -it openbao-0 -- \
  bao kv put secret/<path> key=value`, then create an `ExternalSecret` referencing
  `kind: ClusterSecretStore, name: openbao` (see gitops/README.md).
- Re-init runbook (wipe): only way to re-run `initialize` (e.g. after fixing the stanza) or recover
  a broken break-glass, since root is revoked and there are no recovery keys. Safe only if OpenBao
  holds nothing you need (its Raft data is destroyed). Ensure the corrected config is on `main` and
  reconciled first, then: `flux suspend hr openbao -n openbao` ->
  `kubectl -n openbao scale statefulset openbao --replicas=0` -> (wait for the pod to terminate) ->
  `kubectl -n openbao delete pvc data-openbao-0` -> `kubectl -n openbao scale statefulset openbao
  --replicas=1` -> `flux resume hr openbao -n openbao`. The explicit scale back to 1 is what
  recreates the pod (the HelmRelease has no drift detection, so resume alone will not — Helm sees
  no change). The StatefulSet provisions a fresh `data-openbao-0`; OpenBao auto-unseals and re-runs
  self-init. Confirm with `bao login -method=userpass username=admin`. (Confirm the PVC name first:
  `kubectl -n openbao get pvc`.)
- Seal-key rotation runbook: generate a new key, set the old as `previous_key`/`previous_key_id`
  and the new as `current_key`/`current_key_id` in the seal stanza, restart so OpenBao rewraps,
  then drop the previous key. With the key sourced from Terraform, rotate by adding a second
  `random_bytes` and updating the injected env + seal stanza.
- Upgrade runbook: compare against https://github.com/openbao/openbao-helm/releases (chart) and
  https://github.com/openbao/openbao/releases (binary). Bump the HelmRelease `version`, commit to
  `main`; Flux reconciles. A chart upgrade that rolls the pod auto-unseals again (static seal).
  Read release notes before crossing an OpenBao binary major and re-confirm the static-seal and
  self-init config still parse.
- Migration note (one-time): this replaced an earlier HashiCorp Vault HelmRelease (`vault` in the
  `vault` namespace). Flux prunes that release and namespace, but the Vault StatefulSet PVC is not
  auto-deleted — remove it manually once: `kubectl -n vault delete pvc -l app.kubernetes.io/name=vault`
  then `kubectl delete ns vault` if it lingers. The old Vault unseal keys/root token can be discarded.

### External Secrets Operator (ESO)
- Current version: chart 2.7.0 (appVersion v2.7.0), pinned in
  `gitops/infrastructure/secrets/external-secrets/helmrelease.yaml`.
- Deployed by: Flux (HelmRelease `external-secrets` in the `external-secrets` namespace), chart
  repo https://charts.external-secrets.io. CRDs installed by the chart (`installCRDs`).
- Configured: 2026-06-27
- Check by: 2026-07-27 (monthly)
- Purpose: syncs OpenBao paths into native k8s Secrets. The `ClusterSecretStore` `openbao`
  (`gitops/infrastructure/secrets/external-secrets/`) targets `http://openbao.openbao.svc:8200`
  (kv-v2 at `secret/`) and authenticates with Kubernetes auth — ESO presents its own
  ServiceAccount token, OpenBao validates it via TokenReview and issues a short-lived token. No
  static credential is stored. First consumer: the Cloudflare token ExternalSecrets, declared
  next to their consumers in `gitops/infrastructure/controllers/{cert-manager,external-dns}/cloudflare-secret.yaml`.
- Auth dependency: OpenBao's Kubernetes auth role `external-secrets` is bound to SA
  `external-secrets/external-secrets`; the ClusterRoleBinding `openbao-auth-delegator`
  (`secrets/openbao/auth-delegator.yaml`) grants OpenBao's SA `system:auth-delegator` so it
  can call TokenReview. If logins fail with a 403/permission error, check that binding first; if a
  future OpenBao enforces token audience, set a matching `audience` on the role and `audiences` on
  the store's `serviceAccountRef`.
- Runbook: compare against https://github.com/external-secrets/external-secrets/releases. Bump the
  HelmRelease `version`, commit to `main`; Flux reconciles. Read release notes for CRD/API version
  changes before crossing a major.

### Application CI/CD (reusable workflows + GHCR)
- Components: reusable GitHub Actions workflows `.github/workflows/build.yml` and `deploy.yml`,
  called from consuming app repos (see `docs/deploying-an-app.md`). `build` pushes images to GHCR;
  `deploy` pins an image tag into an app repo's env overlay (Flux then reconciles it).
- Pinned: actions `actions/checkout@v4`, `docker/login-action@v3`, `docker/setup-buildx-action@v3`,
  `docker/build-push-action@v6`; kustomize `v5.4.3` (downloaded in `deploy.yml`).
- Configured: 2026-06-28
- Check by: 2026-09-28 (quarterly)
- Runbook: bump the action major tags and the kustomize version in the two workflow files; commit
  to `main`. Consuming repos reference them as `@main`, so they pick up changes automatically —
  keep workflow inputs backward compatible, or have consumers pin a tag and bump deliberately.
- GHCR pull token: a `read:packages` PAT in OpenBao `secret/ghcr` (ESO syncs it as the `ghcr`
  dockerconfigjson pull secret into dev/uat/prod via
  `gitops/infrastructure/configs/ghcr-pull-secret.yaml`). Rotate: create a new PAT, re-run
  `bao kv put secret/ghcr username=<user> token=<pat>`; ESO re-syncs. Check yearly / on policy.
- Onboarding touch-points (per app): a registration file under `gitops/apps/registrations/`, and
  (if the app needs a DB) a managed role in each env `pg` cluster — see `docs/deploying-an-app.md`.

### Flux notifications (Slack app-deploy alerts)
- Components: a notification-controller `Provider` (type slack) + `Alert`, plus the
  `slack-webhook` ExternalSecret, all in `flux-system` and declared in
  `gitops/infrastructure/configs/notifications.yaml`. The controller ships with Flux
  (gotk-components), so there is no separate version to track — it follows the Flux entry above.
- Configured: 2026-08-16
- Check by: with Flux (monthly) — only re-confirm the Provider/Alert API version
  (`notification.toolkit.fluxcd.io/v1beta3`) still parses after a Flux major bump.
- Purpose: posts to Slack when an app is deployed or fails to deploy. The Alert watches the
  per-app Flux Kustomizations (those labelled `app.kubernetes.io/part-of: apps`, applied at
  `gitops/apps/registrations/kustomization.yaml`) at `eventSeverity: info`, so both a successful
  apply and a failed one notify. Infra Kustomizations are unlabelled and stay out of the channel.
  New apps inherit the label automatically — no per-app wiring.
- Webhook (seeded secret): create a Slack incoming webhook, then
  `kubectl -n openbao exec -it openbao-0 -- bao kv put secret/slack webhook-url=<webhook-url>`.
  ESO renders the `slack-webhook` Secret (key `address`) the Provider reads. Until seeded the
  ExternalSecret stays NotReady and no messages send — it gates nothing else. To rotate: create a
  new webhook in Slack, re-run the same `bao kv put`, delete the old webhook.
- Runbook: to change scope/severity edit `notifications.yaml` (eventSeverity `error` for
  failures-only; adjust the `matchLabels` to widen/narrow which Kustomizations fire), commit to
  `main`; Flux reconciles. Verify wiring with `flux get alerts` / `flux get providers`, or force a
  test with `flux reconcile kustomization <app>-dev --with-source`.

### Bastion OS packages (NAT)
- Current: iptables-persistent (from Ubuntu 24.04 repos)
- Configured: 2026-06-14
- Check by: weekly (see Routine checks)
- Runbook: NAT config lives in
  `iac/hetzner/network/cloud-init/bastion.yaml`. Patches apply via normal
  `apt upgrade` on the bastion. If the box is rebuilt, cloud-init re-applies the
  IP-forwarding sysctl and the MASQUERADE rule automatically.
