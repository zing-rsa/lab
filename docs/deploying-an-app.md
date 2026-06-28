# Deploying an application

How to deploy an app onto this cluster. Apps live in their own GitHub repos and hold their own
source, Dockerfile and Kubernetes manifests. This `lab` repo provides three things:

- reusable GitHub Actions workflows (`build`, `deploy`) you call from your app repo
- a Flux registration that points Flux at your app repo and reconciles it per environment
- platform conventions for secrets and databases (OpenBao + ESO, CloudNativePG)

Environments are the shared namespaces `dev`, `uat`, `prod`. Apps are isolated by name, by their
own database/role, and by DNS hostname. Promotion dev to uat to prod is a Git change.

## Lifecycle

dev tracks commits (continuous); uat/prod track released versions.

1. Open a PR. CI builds the image (no deploy).
2. Merge to the default branch. CI builds and pushes `ghcr.io/<owner>/<repo>:<sha>`, then deploy
   pins that SHA into `deploy/overlays/dev`; Flux rolls it out to `dev`.
3. Cut a release: publish a GitHub Release `vX.Y.Z`. CI builds `ghcr.io/<owner>/<repo>:vX.Y.Z`
   and deploys it to `uat`.
4. Promote to prod: run the workflow manually (workflow_dispatch) with `env=prod`, `version=vX.Y.Z`.
5. Rollback: the same manual run with an older version.

## What your app repo must contain

### Dockerfile

A normal Dockerfile at the repo root (or pass `dockerfile:` to the build workflow).

### deploy/ manifests (Kustomize)

```
deploy/
  base/
    kustomization.yaml
    deployment.yaml
    service.yaml
  overlays/
    dev/   { kustomization.yaml, httproute.yaml, externalsecret.yaml, database.yaml }
    uat/   { same }
    prod/  { same }
```

`base/deployment.yaml` — note the image is the bare `ghcr.io/<owner>/<repo>` (no tag; the deploy
workflow sets the tag per env) and the `ghcr` pull secret for private images:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: myapp
  labels: { app: myapp }
spec:
  replicas: 1
  selector: { matchLabels: { app: myapp } }
  template:
    metadata:
      labels: { app: myapp }
    spec:
      imagePullSecrets:
        - name: ghcr
      containers:
        - name: myapp
          image: ghcr.io/<owner>/myapp
          ports: [{ containerPort: 8080 }]
```

`base/service.yaml` — a ClusterIP Service on the app's port.

`base/kustomization.yaml`:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - deployment.yaml
  - service.yaml
```

`overlays/dev/kustomization.yaml` — sets the namespace and the image tag (the deploy workflow
edits `images:` via `kustomize edit set image`), and pulls in the per-env resources:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: dev
resources:
  - ../../base
  - httproute.yaml
  - externalsecret.yaml
  - database.yaml
images:
  - name: ghcr.io/<owner>/myapp
    newTag: latest   # managed by the deploy workflow
```

`overlays/dev/httproute.yaml` — routes a hostname to the app via the shared Gateway. Per env use
`<app>.dev.zingdev.xyz` / `<app>.uat.zingdev.xyz` / `<app>.zingdev.xyz`, and the matching
`sectionName` (`dev-https` / `uat-https` / `prod-https`):

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: myapp
spec:
  parentRefs:
    - name: main
      namespace: envoy-gateway-system
      sectionName: dev-https
  hostnames:
    - myapp.dev.zingdev.xyz
  rules:
    - backendRefs:
        - name: myapp
          port: 80
```

### CI/CD caller workflow (`.github/workflows/ci.yml` in your app repo)

```yaml
name: ci
on:
  pull_request:
  push:
    branches: [main]
  release:
    types: [published]
  workflow_dispatch:
    inputs:
      env: { description: "uat or prod", required: true }
      version: { description: "image tag to deploy, e.g. v1.0.0", required: true }

jobs:
  # PR, merge to main, and a published release all build the image.
  build:
    if: github.event_name != 'workflow_dispatch'
    permissions: { contents: read, packages: write }
    uses: <owner>/lab/.github/workflows/build.yml@main

  # Every merge to main ships the commit to dev (continuous).
  deploy-dev:
    if: github.event_name == 'push'
    needs: build
    permissions: { contents: write }
    uses: <owner>/lab/.github/workflows/deploy.yml@main
    with: { env: dev, tag: ${{ github.sha }} }

  # Publishing a GitHub Release (vX.Y.Z) ships that version to uat.
  deploy-uat:
    if: github.event_name == 'release'
    needs: build
    permissions: { contents: write }
    uses: <owner>/lab/.github/workflows/deploy.yml@main
    with: { env: uat, tag: ${{ github.event.release.tag_name }} }

  # Manual: promote a version to prod, or roll any env back to an older version.
  deploy-manual:
    if: github.event_name == 'workflow_dispatch'
    permissions: { contents: write }
    uses: <owner>/lab/.github/workflows/deploy.yml@main
    with: { env: ${{ inputs.env }}, tag: ${{ inputs.version }} }
```

PR builds only; merge to `main` builds and deploys to dev; publishing a Release builds the
versioned image and deploys it to uat; the manual run promotes a version to prod or rolls back.
Prod is never reached automatically — it is always a deliberate manual run.

## Onboarding in the lab repo (one-time per app)

### 1. Register the app with Flux

Add `gitops/apps/registrations/<app>.yaml`:

```yaml
apiVersion: source.toolkit.fluxcd.io/v1
kind: GitRepository
metadata:
  name: myapp
  namespace: flux-system
spec:
  interval: 1m
  ref: { branch: main }
  url: ssh://git@github.com/<owner>/myapp.git
  secretRef: { name: myapp-deploy-key }   # omit for a public repo
---
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
metadata: { name: myapp-dev, namespace: flux-system }
spec:
  interval: 10m
  retryInterval: 1m
  dependsOn: [{ name: infra-configs }]
  sourceRef: { kind: GitRepository, name: myapp }
  path: ./deploy/overlays/dev
  targetNamespace: dev
  prune: true
# ...repeat Kustomization for uat (path .../uat, targetNamespace uat) and prod.
```

Then add `- <app>.yaml` to `gitops/apps/registrations/kustomization.yaml`.

### 2. Give Flux read access (private repos only)

Create a read-only deploy key on the app repo, then create the secret Flux references:

```sh
flux create secret git myapp-deploy-key \
  --url=ssh://git@github.com/<owner>/myapp.git \
  --private-key-file=./myapp-flux-key
```

(For a fully declarative alternative, seed the private key into OpenBao at
`secret/flux/myapp-deploy-key` and render the `flux-system` secret with an ExternalSecret.)

### 3. Seed the GHCR pull token (one-time for the whole cluster, not per app)

Private images need a `read:packages` token. Seed it once; ESO syncs the `ghcr` pull secret into
every env namespace:

```sh
bao kv put secret/ghcr username=<github-user> token=<read-packages-pat>
```

## Secrets for your app

Declare an ExternalSecret in each overlay (`externalsecret.yaml`) pulling from OpenBao. The store
`openbao` is cluster-wide; the path convention is `secret/apps/<app>/<env>`:

```yaml
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata: { name: myapp }
spec:
  refreshInterval: 1h
  secretStoreRef: { kind: ClusterSecretStore, name: openbao }
  target: { name: myapp }
  dataFrom:
    - extract: { key: apps/myapp/dev }
```

Seed values once (per env) — same mechanism as any platform secret:

```sh
bao kv put secret/apps/myapp/dev API_KEY=... OTHER=...
```

## Database for your app (optional)

Apps share one CloudNativePG cluster per env (`pg`); each app gets its own database and role.

1. Seed the role password and have ESO render the role secret. In your overlay add an
   ExternalSecret producing a `myapp-db` secret with keys `username` and `password`:

   ```sh
   bao kv put secret/apps/myapp/dev db-username=myapp db-password=<generated>
   ```

   ```yaml
   apiVersion: external-secrets.io/v1
   kind: ExternalSecret
   metadata: { name: myapp-db }
   spec:
     refreshInterval: 1h
     secretStoreRef: { kind: ClusterSecretStore, name: openbao }
     target: { name: myapp-db }
     data:
       - secretKey: username
         remoteRef: { key: apps/myapp/dev, property: db-username }
       - secretKey: password
         remoteRef: { key: apps/myapp/dev, property: db-password }
   ```

2. Add the role to the shared cluster (lab repo) — in
   `gitops/infrastructure/configs/postgres/<env>.yaml` under `spec.managed.roles`:

   ```yaml
   spec:
     managed:
       roles:
         - name: myapp
           ensure: present
           login: true
           passwordSecret: { name: myapp-db }
   ```

3. Declare the database in your overlay (`database.yaml`), owned by the role:

   ```yaml
   apiVersion: postgresql.cnpg.io/v1
   kind: Database
   metadata: { name: myapp }
   spec:
     cluster: { name: pg }
     name: myapp
     owner: myapp
   ```

Your app then connects to host `pg-rw.<env>.svc`, database `myapp`, using the `myapp-db`
credentials.

## Releasing and promotion

- dev is continuous: every merge to `main` deploys that commit's SHA, no action needed.
- To cut a version, publish a **GitHub Release** with tag `vX.Y.Z` (the Release creates the git
  tag). CI builds `ghcr.io/<owner>/<app>:vX.Y.Z` and deploys it to **uat** automatically.
- To promote to **prod**, run the `ci` workflow via "Run workflow" (workflow_dispatch) with
  `env=prod` and `version=vX.Y.Z`. Prod is always this deliberate manual step.
- **Rollback** is the same manual run with an older version (e.g. `env=prod`, `version=v0.9.0`).

Each deploy pins the exact image tag into the env overlay and commits; Flux rolls it out. Because
the version tag is immutable in GHCR, promoting and rolling back always ship the identical image
that was validated in uat.
