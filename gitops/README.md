# GitOps

Desired state for the cluster, reconciled continuously by Flux (installed by
`infra/cluster`). Nothing here is applied by hand — Flux pulls this tree and
makes the cluster match it. Change the cluster by committing.

## Layout

```
gitops/
├── clusters/homelab/        # per-cluster entrypoint (Flux syncs this dir)
│   ├── flux-system/         # Flux's own components (written by bootstrap)
│   ├── infrastructure.yaml  # → infrastructure/  (controllers, then configs)
│   └── apps.yaml            # → apps/<env>        (after infrastructure)
├── infrastructure/
│   ├── controllers/         # cert-manager, Envoy Gateway (HelmReleases + CRDs)
│   └── configs/             # Gateway, ClusterIssuer (need the CRDs above first)
└── apps/
    ├── base/<app>/          # environment-agnostic manifests
    ├── dev/                 # → dev ns;  auto-bumped by image automation
    ├── uat/                 # → uat ns;  promoted by commit
    └── prod/                # → prod ns; promoted by commit
```

## SDLC flow (dev → uat → prod)

All three environments live on this one cluster, separated by namespace.

1. **Build** — app repo CI builds and pushes a tagged image to GHCR (`PR → CI`).
2. **dev** — Flux image automation watches GHCR and commits the new tag into
   `apps/dev/`, which auto-deploys to the `dev` namespace (`merge → CD dev`).
3. **uat / prod** — promotion is a Git change: bump `newTag` in `apps/uat` or
   `apps/prod` via a commit/PR (`manual → promote`). Fully audited in history.

> Image automation is not wired yet — the overlays use a public demo image. Add
> `ImageRepository`/`ImagePolicy`/`ImageUpdateAutomation` and the
> `# {"$imagepolicy": ...}` marker (see `apps/dev/kustomization.yaml`) when your
> first real app image is in GHCR.

## Adding a component

- **Platform** (operator/chart): add a HelmRelease under
  `infrastructure/controllers/` and its custom resources under
  `infrastructure/configs/`, then list them in the respective
  `kustomization.yaml`.
- **App**: add a base under `apps/base/<app>/`, then reference it from each
  environment overlay.

## Roadmap (not yet added)

- **Vault** + Vault Secrets Operator → `infrastructure/controllers/`
- **Grafana LGTM** observability stack → `infrastructure/controllers/`
- **HTTPS**: cert-manager-issued certs on the Gateway TLS listener
- **external-dns**: auto-manage Route53 records for HTTPRoute hostnames
