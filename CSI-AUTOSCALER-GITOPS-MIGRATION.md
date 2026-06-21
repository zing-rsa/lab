# CSI + autoscaler GitOps migration plan

Phased how-to for moving the hcloud CSI driver and cluster-autoscaler out of Terraform
(`iac/hetzner/cluster`) and into a Flux-reconciled provider folder under `gitops/`.
Companion to the boundary rationale in `desired-hetzner-architecture.md`.

Status: planned, not yet executed. The IaC is currently applied and gitops reconciled,
so this is a live migration — follow the phases in order and verify at each cutover.

# Why (the short version)

The old split kept all provider-specific glue in Terraform "to stay portable". That
reasoning doesn't hold: portability comes from isolating provider coupling into one
swappable place, not from which tool manages it. The real boundary is "must exist before
Flux can reconcile, or has no Kubernetes API" stays in Terraform; everything else is
GitOps. CSI and the autoscaler are reconcilable once the cluster can schedule, so they
belong in gitops. Moving them also turns chart bumps into a git commit instead of a
`terraform apply` through the SSH tunnel, and lets Flux's helm-controller handle drift.

# Scope

Moves to gitops:
- hcloud CSI driver (`csi.tf`)
- cluster-autoscaler (`autoscaler.tf`)

Stays in Terraform (unchanged by this work):
- Flux bootstrap (`flux.tf`)
- hcloud CCM (`ccm.tf`) — the schedule-unblocker. It clears the node `uninitialized`
  taint; nothing schedules (including Flux controllers) until it runs, so it is a genuine
  pre-Flux concern. Leaving it in gitops would force Flux controllers to tolerate the
  taint. Kept in Terraform for ordering, not for portability.
- secret-zero (`secrets.tf`) — the hcloud token and the Cloudflare token/namespaces.

# The one tricky bit: secrets

Neither moved component needs a secrets-in-git mechanism (no SOPS, no Vault) for this
migration, because the secrets they consume stay Terraform-owned and are simply
referenced by name from the gitops HelmReleases:

1. hcloud token — already exists as the `hcloud` secret in `kube-system` (created by
   `kubernetes_secret.hcloud`). CSI and the autoscaler reference it by name. No change.
2. autoscaler node-init — the autoscaler bakes the k3s join token, join endpoint and k3s
   version into the cloud-init for new nodes. Only Terraform's compute remote state has
   those values, and the join token is sensitive. So Terraform renders the cloud-init and
   writes it as a new `kube-system` secret (e.g. `autoscaler-node-init`, key `cloud-init`,
   value = the base64 user-data the hcloud autoscaler expects). The gitops HelmRelease
   maps it to `HCLOUD_CLOUD_INIT` via `extraEnvSecrets`. This keeps the sensitive,
   state-derived material in Terraform while the chart/release moves to Flux.

Everything else the autoscaler needs (instance type, region, image, network, SSH key,
pool min/max) is non-secret config and becomes git-tracked values in the HelmRelease.

# Target gitops layout

A new provider folder, reconciled before the controllers (CSI provides the default
StorageClass that observability/Postgres/Vault depend on):

    gitops/infrastructure/providers/hetzner/
      kustomization.yaml
      helmrepositories.yaml      # charts.hetzner.cloud + kubernetes.github.io/autoscaler
      csi.yaml                   # HelmRelease hcloud-csi (kube-system)
      autoscaler.yaml            # HelmRelease cluster-autoscaler (kube-system)

Wiring it into the reconcile order (in `gitops/infrastructure.yaml`):
- Add an `infra-providers` Flux Kustomization (path `./gitops/infrastructure/providers`,
  `wait: true`).
- Make `infra-controllers` `dependsOn` `infra-providers`.

Resulting order: flux-system -> infra-providers -> infra-controllers -> infra-configs ->
apps. The dependsOn matters for a clean rebuild; during the live migration below the
cluster is already up, so adoption order is what matters, not Kustomization order.

# Phases

Each moved release uses the same TF -> Flux handoff: `terraform state rm` the release so
Terraform forgets it but leaves it running, then let Flux adopt the existing release.
Keep chart version and values byte-identical at cutover so adoption is a no-op, not an
upgrade. Verify, then delete the Terraform code.

## Phase 0 — prep (no cluster change)

1. Author the provider folder manifests (CSI + autoscaler HelmReleases, HelmRepositories,
   kustomization) on a branch. Pin CSI to the currently-applied `2.21.2` and autoscaler to
   `9.57.0` (match `iac/hetzner/cluster/variables.tf`).
2. Do NOT commit to the path Flux reconciles yet, or stage it behind the `infra-providers`
   Kustomization not-yet-added. Review only.

## Phase 1 — autoscaler (low risk)

The autoscaler only creates/removes nodes; a brief absence just pauses scaling, no
workload impact. Good first cutover.

1. Add `kubernetes_secret.autoscaler_node_init` to the TF cluster stack: render the
   existing `cloud-init/autoscaler-agent.yaml.tftpl` (same `templatefile` inputs already
   read from `data.terraform_remote_state.compute`), base64-encode, store under key
   `cloud-init`. Keep `helm_release.cluster_autoscaler` for now. `terraform apply` —
   the secret now exists alongside the running release.
2. `terraform state rm helm_release.cluster_autoscaler` (release keeps running).
3. Commit the autoscaler HelmRelease + HelmRepository to gitops and let Flux reconcile.
   helm-controller adopts the existing `cluster-autoscaler` release (same name/namespace).
4. Verify: autoscaler pod healthy, `kubectl -n kube-system logs` clean, scale-from-zero
   still works (cordon/drain test or a pending pod). Confirm new nodes still join (the
   node-init secret path is correct).
5. Delete `autoscaler.tf` and the now-unused autoscaler chart variables (keep the
   node-init secret + `data.tf`). `terraform apply` — no-op for the release.

Fallback if adoption misbehaves: `terraform destroy -target helm_release.cluster_autoscaler`
then let Flux install fresh — acceptable here given the no-impact window.

## Phase 2 — CSI (delicate, do after autoscaler is proven)

CSI is in the storage path for running stateful pods, so avoid any destroy/reinstall that
could disrupt volume attach/detach. Adoption with identical values only.

1. Commit the CSI HelmRelease + hetzner HelmRepository to gitops, version `2.21.2`, with
   the same `storageClasses` values (`hcloud-volumes`, default, reclaim Delete).
2. `terraform state rm helm_release.hcloud_csi` (driver keeps running).
3. Let Flux adopt. Verify: CSI controller/node pods unchanged, `kubectl get storageclass`
   still shows `hcloud-volumes` as default, and a throwaway PVC binds and deletes cleanly.
   Do NOT change the chart version in the same step as adoption.
4. Delete `csi.tf` and the CSI chart variable. `terraform apply` — no-op.

## Phase 3 — reconcile ordering

Add the `infra-providers` Flux Kustomization and the `infra-controllers` dependsOn in
`gitops/infrastructure.yaml`. This is for correctness on a clean rebuild (CSI before the
observability/Postgres workloads that need the default StorageClass).

## Phase 4 — docs + cleanup

1. Update `MAINTENANCE.md`: the CSI and autoscaler chart-version runbooks change from
   `terraform -chdir=iac/hetzner/cluster apply` to "edit the HelmRelease version and
   commit" (Flux). Move their version-tracking entries accordingly. The autoscaler entry
   gains the node-init secret note. CCM stays as-is.
2. Update `gitops/README.md` layout section to mention `infrastructure/providers/hetzner`.
3. Trim unused variables/outputs from the TF cluster stack.

# Rollback

Per phase, before deleting the TF code: if Flux adoption fails, re-import into Terraform
(`terraform import helm_release.<name> <namespace>/<release>`) or revert the gitops commit
and let the still-present TF code re-manage. Because each cutover is `state rm` (not
destroy), the running release is never torn down, so rollback is low-risk until Phase 4
removes the TF code.

# Out of scope / later

- Vault + External Secrets (roadmap #6). It does NOT unblock this migration: Vault needs
  CSI for storage and CCM to schedule, both of which need the hcloud token — so the
  hcloud token can never come from Vault (circular dependency). Vault is for downstream
  app/DB/dynamic secrets, handled independently later. If the Cloudflare token should
  leave Terraform sooner, SOPS+age is the right-sized tool, not Vault.
- Moving CCM to gitops — not planned; it stays in Terraform as the schedule-unblocker.
