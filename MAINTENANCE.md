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
- hcloud CSI driver: check for a newer chart release and bump the pin.
- Flux: check for a new flux2 release and bump the flux provider pin.
- cluster-autoscaler: check for a newer chart release and bump the pin.
- Envoy Gateway: check for a newer chart release and bump the HelmRelease pin.
- cert-manager: check for a newer chart release and bump the HelmRelease pin.
- external-dns: check for a newer chart release and bump the HelmRelease pin.
- kube-prometheus-stack: check for a newer chart release and bump the HelmRelease pin (read
  release notes for CRD/values changes before crossing a major).
- Loki / Tempo / Alloy: check for newer chart releases and bump the HelmRelease pins (read
  release notes for values-schema changes before crossing a major — Loki especially).
- CloudNativePG operator: check for a newer chart release and bump the HelmRelease pin (read
  release notes for CRD/values changes before crossing a major).
- Postgres image: check whether the pinned `imageName` minor is behind and bump it (a minor is
  a rolling restart). A major upgrade is a deliberate, manual operation — never silent.

Yearly
- Base image (Ubuntu LTS) release/EOL review; plan rebuild onto a newer LTS if needed.
- Gateway API CRDs (bundled with the Envoy Gateway chart): review the supported API
  version when bumping Envoy Gateway.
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
  nodes (`infra/hetzner/compute/variables.tf`, `image`).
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
  (`infra/hetzner/compute/cloud-init/{server,agent}.yaml.tftpl`): default via the network
  gateway 10.0.0.1 (forwards to the bastion NAT per the 0.0.0.0/0 network route) and
  public resolvers 1.1.1.1 / 8.8.8.8. Symptom if broken: cloud-init k3s install fails with
  "Could not resolve host get.k3s.io".

### k3s
- Current version: v1.35.5+k3s1 (pinned via `k3s_version` in
  `infra/hetzner/compute/variables.tf`)
- Configured: 2026-06-14
- Check by: 2026-07-14 (monthly)
- Runbook: bump `k3s_version` to the new stable. New nodes pick it up via cloud-init.
  To upgrade existing nodes, either re-run the install script on each node with the new
  `INSTALL_K3S_VERSION`, or adopt the system-upgrade-controller later. Always upgrade
  control-plane nodes one at a time (etcd quorum), servers before agents.
- Control-plane taint: servers install with `--node-taint CriticalAddonsOnly=true:NoExecute`
  (see `cloud-init/server.yaml.tftpl`) to keep workloads off the control-plane. This
  only applies at node registration — control-plane nodes created before this was added
  must be tainted live (`kubectl taint node <cp> CriticalAddonsOnly=true:NoExecute`) or
  recreated one at a time with `terraform apply -replace`.

### hcloud cloud-controller-manager (CCM)
- Current version: chart/app 1.32.0 (pinned `ccm_chart_version` in
  `infra/hetzner/cluster/variables.tf`)
- Deployed by: `infra/hetzner/cluster` (Helm release `hccm` in `kube-system`).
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
  `terraform -chdir=infra/hetzner/cluster apply`.
- Gotcha: the cluster stack's kubernetes/helm providers reach the API over the SSH
  tunnel only. Before any plan/apply: fetch `~/.kube/zing-lab` and open
  `ssh -J root@<bastion> -L 6443:127.0.0.1:6443 -N root@<cp-0>`.

### hcloud CSI driver
- Current version: chart/app 2.21.2 (pinned `csi_chart_version` in
  `infra/hetzner/cluster/variables.tf`)
- Deployed by: `infra/hetzner/cluster` (Helm release `hcloud-csi` in `kube-system`).
- Configured: 2026-06-15
- Check by: 2026-07-15 (monthly)
- Purpose: dynamic PersistentVolumes backed by Hetzner Cloud Volumes. Provides the
  default StorageClass `hcloud-volumes` (reclaimPolicy Delete). Reuses the kube-system
  `hcloud` secret (token key) created for the CCM.
- Runbook: compare against https://github.com/hetznercloud/csi-driver/releases. Bump
  `csi_chart_version`, then re-apply the cluster stack (tunnel open):
  `terraform -chdir=infra/hetzner/cluster apply`.

### cluster-autoscaler (hcloud)
- Current version: chart 9.57.0 (pinned `autoscaler_chart_version` in
  `infra/hetzner/cluster/variables.tf`)
- Deployed by: `infra/hetzner/cluster` (Helm release `cluster-autoscaler` in
  `kube-system`), official hcloud cloud provider.
- Configured: 2026-06-15
- Check by: 2026-07-15 (monthly)
- Purpose: scales the `autoscaled` node pool (default min 0 / max 3, cx23, nbg1) from
  zero, on top of the static baseline worker. New nodes are private-only, attached to
  the cluster network, untainted (schedulable), and join via the cloud-init in
  `infra/hetzner/cluster/cloud-init/autoscaler-agent.yaml.tftpl`.
- Requires: the static baseline worker (cluster `worker_count >= 1`). The control-plane
  is tainted unschedulable, so that worker is the only home for the autoscaler pod and
  other CP-taint-intolerant controllers; without it the autoscaler can never start to
  scale up (deadlock). Do not set both `worker_count = 0` and `autoscaler_min = 0`.
- Depends on: the compute stack's state (read via terraform_remote_state) for the k3s
  join token, endpoint, and version. If the k3s token or first CP IP change, re-apply
  the cluster stack so the baked HCLOUD_CLOUD_INIT is refreshed.
- Gotcha: the autoscaler-agent cloud-init must stay in sync with the static agent
  (`infra/hetzner/compute/cloud-init/agent.yaml.tftpl`) MINUS the static --node-ip
  (autoscaled nodes use DHCP). If you change node networking, change both.
- Runbook: compare against https://github.com/kubernetes/autoscaler/releases (chart tag
  `cluster-autoscaler-chart-*`). Bump `autoscaler_chart_version`, then re-apply the
  cluster stack (tunnel open).

### Flux (GitOps)
- Current version: flux 2.8.8 via the `fluxcd/flux` provider pinned `~> 1.8`
  (`infra/hetzner/cluster/backend.tf`). `flux_bootstrap_git` uses `embedded_manifests`,
  so the Flux version follows the provider pin (provider 1.8.x bundles flux 2.8.x).
- Deployed by: `infra/hetzner/cluster` (`flux_bootstrap_git`), reconciling the repo's
  `gitops/` tree on `main`. Flux components live in `gitops/flux-system`.
- Configured: 2026-06-15
- Check by: 2026-07-15 (monthly)
- Runbook: check https://github.com/fluxcd/flux2/releases. Bump the flux provider pin
  to the version bundling the desired flux release, `terraform init -upgrade`, then
  `terraform apply` (tunnel open). Verify with `flux check` / `flux get kustomizations`.

### Bootstrap secrets (secret-zero)
- Items: kube-system `hcloud` (Hetzner API token), `cloudflare-api-token` in the
  cert-manager and external-dns namespaces, and the Flux SSH deploy key on the GitHub
  repo (generated by Terraform, stored in-cluster as `flux-system`).
- Configured: 2026-06-15
- Check by: yearly (or on provider rotation policy)
- Runbook: these are managed by `infra/hetzner/cluster`. To rotate the hcloud or
  Cloudflare token, create the new token at the provider, update the `TF_VAR_*` value,
  and `terraform apply`. To rotate the Flux deploy key, taint `tls_private_key.flux`
  and apply (re-registers the deploy key and updates the in-cluster secret). These stay
  outside Vault by necessity (they bootstrap the platform Vault will later run on).

### Terraform kubernetes / helm / flux / github / tls providers
- Current versions: kubernetes `~> 2.31`, helm `~> 2.17`, flux `~> 1.8`,
  github `~> 6.12`, tls `~> 4.0` (`infra/hetzner/cluster/backend.tf`)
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
  nodes are private-only), set in `infra/hetzner/cluster/ccm.tf`. This keeps the gitops tree
  provider-neutral. If the LB stops provisioning or can't reach targets, check those CCM env
  values and the CCM logs. A per-Service annotation on the envoy Service overrides the
  defaults if a one-off is ever needed.

### cert-manager
- Current version: chart/app 1.20.2 (pinned in
  `gitops/infrastructure/controllers/cert-manager/helmrelease.yaml`)
- Deployed by: Flux (HelmRelease `cert-manager` in the Terraform-owned `cert-manager`
  namespace), chart repo https://charts.jetstack.io. CRDs installed via `crds.enabled`.
- Configured: 2026-06-15
- Check by: 2026-07-15 (monthly)
- Purpose: issues the per-env wildcard certs (`*.dev/uat/prod.zingdev.xyz`) via DNS-01
  (Cloudflare). ClusterIssuers `letsencrypt-staging` / `letsencrypt-prod` live in
  `gitops/infrastructure/configs/cluster-issuers.yaml`.
- Runbook: compare against https://github.com/cert-manager/cert-manager/releases. Bump the
  HelmRelease `version`, commit to `main`. Read the release notes before crossing a minor
  for CRD/API changes.
- Note: certs currently issue against Let's Encrypt staging. To go live, switch the
  Certificates' `issuerRef.name` to `letsencrypt-prod` in
  `gitops/infrastructure/configs/certificates.yaml` and delete the old staging secrets.

### external-dns
- Current version: chart 1.21.1 / app 0.21.0 (pinned in
  `gitops/infrastructure/controllers/external-dns/helmrelease.yaml`)
- Deployed by: Flux (HelmRelease `external-dns` in the Terraform-owned `external-dns`
  namespace), chart repo https://kubernetes-sigs.github.io/external-dns/.
- Configured: 2026-06-15
- Check by: 2026-07-15 (monthly)
- Purpose: syncs Cloudflare DNS records from Gateway API HTTPRoutes (source
  `gateway-httproute`) pointing at the Gateway LB. Scoped to `zingdev.xyz`,
  `txtOwnerId=zing-lab`, `policy=sync`. Reads CF token from the Terraform-created
  `cloudflare-api-token` secret (key `api-token`).
- Runbook: compare against https://github.com/kubernetes-sigs/external-dns/releases (Helm
  chart tag `external-dns-helm-chart-*`). Bump the HelmRelease `version`, commit to `main`.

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
  -o jsonpath='{.data.admin-password}' | base64 -d`. Vault candidate once Vault lands.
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
- Purpose: per-env in-cluster Postgres (one Cluster per env namespace). Currently `dev` only —
  a single instance on a 5Gi `hcloud-volumes` PVC, with `app` database + `app` role and
  credentials in the Secret `pg-app` (dev). PodMonitor enabled so kube-prometheus-stack scrapes
  DB metrics. uat/prod are added by copying `configs/postgres/dev.yaml`.
- Runbook: compare the chart against https://github.com/cloudnative-pg/charts/releases and the
  operator/Postgres support matrix at https://cloudnative-pg.io. Bump the HelmRelease `version`,
  commit to `main`; Flux reconciles. Postgres minor bumps: edit `imageName` in the Cluster CR
  (rolling restart). Postgres major upgrades are manual (declarative offline/online upgrade) —
  read the CNPG docs first.
- DEFERRED (follow-up): automated backups. No WAL archiving / PITR is configured yet. When
  ready, wire Barman Cloud (`.spec.backup.barmanObjectStore`) to an S3 bucket (the existing AWS
  account is the natural home), add the bucket + scoped IAM creds, and store them as an
  in-cluster Secret (Vault later). Until then, dev Postgres data survives pod restarts (PVC) but
  has no off-cluster backup.
- Secrets note: DB credentials are operator-generated in-cluster Secrets for now. Fold into the
  Vault goal when Vault lands.

### Bastion OS packages (NAT)
- Current: iptables-persistent (from Ubuntu 24.04 repos)
- Configured: 2026-06-14
- Check by: weekly (see Routine checks)
- Runbook: NAT config lives in
  `infra/hetzner/network/cloud-init/bastion.yaml`. Patches apply via normal
  `apt upgrade` on the bastion. If the box is rebuilt, cloud-init re-applies the
  IP-forwarding sysctl and the MASQUERADE rule automatically.
