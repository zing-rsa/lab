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
4. Promote to prod: run the `promote` workflow manually (workflow_dispatch) with `env=prod`,
   `version=vX.Y.Z`.
5. Rollback: the same `promote` run with an older version.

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
    dev/   { kustomization.yaml, httproute.yaml, externalsecret.yaml, database.yaml, networkpolicy.yaml }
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
  - networkpolicy.yaml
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

`overlays/dev/networkpolicy.yaml` — an app-scoped default-deny. The namespaces are shared, so
the policy selects the app by label (not the whole namespace) and denies all traffic except what
it lists. Egress excludes the cluster/private ranges (`10.0.0.0/8` covers the Hetzner network and
the k3s pod `10.42/16` and service `10.43/16` CIDRs), which blocks the k8s API and every
in-cluster service — the lateral path an app-level RCE would take — while still allowing public
HTTPS for real outbound dependencies. Start from this and tighten/loosen per app: drop the DB rule
if the app has no database, keep or remove the 443 egress depending on whether it calls external
APIs, and adjust the ingress port to the app's container port.

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: myapp }
spec:
  podSelector:
    matchLabels: { app: myapp }
  policyTypes: [Ingress, Egress]
  ingress:
    # Only the shared Gateway data plane may reach the app.
    - from:
        - namespaceSelector:
            matchLabels: { kubernetes.io/metadata.name: envoy-gateway-system }
      ports:
        - { protocol: TCP, port: 8080 }   # the app's container port
  egress:
    # DNS (CoreDNS in kube-system).
    - to:
        - namespaceSelector:
            matchLabels: { kubernetes.io/metadata.name: kube-system }
          podSelector:
            matchLabels: { k8s-app: kube-dns }
      ports:
        - { protocol: UDP, port: 53 }
        - { protocol: TCP, port: 53 }
    # Postgres (CNPG cluster pods in this namespace) — omit if the app has no database.
    - to:
        - podSelector:
            matchLabels: { cnpg.io/cluster: pg }
      ports:
        - { protocol: TCP, port: 5432 }
    # Public HTTPS only (external APIs) — the except list blocks all in-cluster/private targets.
    - to:
        - ipBlock:
            cidr: 0.0.0.0/0
            except: [10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16]
      ports:
        - { protocol: TCP, port: 443 }
```

k3s enforces NetworkPolicy out of the box, so no CNI setup is needed. If the app defines
kubelet liveness/readiness probes, add an ingress rule allowing the node — probes originate from
the node IP, not a pod, so a pure pod/namespace selector will block them.

### Caller workflows (in your app repo)

Two files, split by intent. `ci.yml` covers everything automatic and build-driven; `promote.yml`
is the deliberate, build-free prod step (it re-pins an existing image, so it never builds).

`.github/workflows/ci.yml` — PR builds, dev on every merge, uat on every Release:

```yaml
name: ci
on:
  pull_request:
  push:
    branches: [main]
  release:
    types: [published]

jobs:
  # PR, merge to main, and a published release all build the image.
  build:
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
```

`.github/workflows/promote.yml` — manual promote to prod, or roll any env back to an older
version. No build: it deploys an image tag that already exists in GHCR.

```yaml
name: promote
on:
  workflow_dispatch:
    inputs:
      env:
        description: "Target env (prod, or uat/dev to roll back)"
        required: true
        type: choice
        default: prod
        options: [prod, uat, dev]
      version: { description: "Existing image tag to deploy, e.g. v1.0.0", required: true }

jobs:
  deploy:
    permissions: { contents: write }
    uses: <owner>/lab/.github/workflows/deploy.yml@main
    with: { env: ${{ inputs.env }}, tag: ${{ inputs.version }} }
```

PR builds only; merge to `main` builds and deploys to dev; publishing a Release builds the
versioned image and deploys it to uat. Prod is never reached by `ci.yml` — it is always a
deliberate `promote` run.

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
  secretRef: { name: flux-system }   # account-scoped key, shared by all apps; omit for a public repo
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

Nothing to do per app. Flux authenticates to GitHub with an account-scoped SSH key registered on
the GitHub user (Settings → SSH and GPG keys), so it can read every repo that user can. The key is
the one created during cluster bootstrap, stored in the `flux-system` secret in the `flux-system`
namespace, which every app `GitRepository` reuses via `secretRef: { name: flux-system }`.

The account key is registered once and grants read/write to all of the user's repos — broader than
a per-repo read-only deploy key, traded for not managing a key per app.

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
   ExternalSecret producing a `myapp-db` secret with keys `username` and `password`. The
   target type MUST be `kubernetes.io/basic-auth`. Generate the password URL-safe (hex or
   alphanumeric) — a `+` or `/` from `openssl rand -base64` silently corrupts a `DATABASE_URL`:

   ```sh
   bao kv put secret/apps/myapp/dev db-username=myapp db-password="$(openssl rand -hex 32)"
   ```

   ```yaml
   apiVersion: external-secrets.io/v1
   kind: ExternalSecret
   metadata: { name: myapp-db }
   spec:
     refreshInterval: 1h
     secretStoreRef: { kind: ClusterSecretStore, name: openbao }
     target:
       name: myapp-db
       template:
         type: kubernetes.io/basic-auth
         metadata:
           labels:
             cnpg.io/reload: "true"   # required for rotation — see below
     data:
       - secretKey: username
         remoteRef: { key: apps/myapp/dev, property: db-username }
       - secretKey: password
         remoteRef: { key: apps/myapp/dev, property: db-password }
   ```

   Two non-obvious CNPG requirements on this Secret:

   - **Type must be `kubernetes.io/basic-auth`.** If it is `Opaque` (ESO's default with no
     `template`), CNPG still creates the role but with no password, and login fails with
     "password authentication failed / no password assigned" — while CNPG still reports the
     role `reconciled`. A Secret's `type` is immutable, so a Secret already created as `Opaque`
     must be deleted (`kubectl -n <env> delete secret myapp-db`) so ESO recreates it.
   - **Label it `cnpg.io/reload: "true"`.** CNPG only watches password Secrets carrying this
     label. Without it, a rotated password is never applied to the role until the Cluster
     object is reconciled by something else — the whole point of failure during a rotation.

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

## Rotating an app's DB password

The password has two consumers: the Postgres role (via `myapp-db`, applied by CNPG) and the
app's `DATABASE_URL` (via `myapp-app`, read at pod start). Both derive from the same OpenBao
key, so a clean rotation updates OpenBao and lets each consumer converge:

1. Rotate the source (URL-safe value):
   ```sh
   bao kv patch secret/apps/myapp/<env> db-password="$(openssl rand -hex 32)"
   ```
2. Force ESO to re-render now instead of waiting up to `refreshInterval`:
   ```sh
   kubectl -n <env> annotate externalsecret myapp-db myapp-app force-sync="$(date +%s)" --overwrite
   ```
3. CNPG applies the new password to the role automatically — but only because `myapp-db`
   carries the `cnpg.io/reload: "true"` label (above). Confirm it converged:
   ```sh
   kubectl -n <env> get cluster pg -o jsonpath='{.status.managedRolesStatus.passwordStatus.myapp.resourceVersion}{"\n"}'
   ```
4. Restart the app so it picks up the new `DATABASE_URL` (`envFrom` is read once, at pod start):
   ```sh
   kubectl -n <env> rollout restart deploy/myapp
   ```

Gotchas learned the hard way:

- **Never use `openssl rand -base64` for a password embedded in a URL** — `+` / `/` corrupt
  `DATABASE_URL` and surface as "password authentication failed" even when the role is correct.
- **On macOS use `base64 --decode`, not `-d`** when reading a secret value back to verify —
  BSD `base64` treats `-d` differently and hands you garbage.
- If `passwordStatus` does not advance in step 3, the `cnpg.io/reload` label is missing or CNPG
  isn't watching the Secret; force one reconcile with
  `kubectl -n <env> annotate cluster pg ops.zingdev/rotated="$(date +%s)" --overwrite`.

## Database migrations

Run schema migrations as an `initContainer` on the app Deployment, using the **same image** as the
app. The kustomize `images:` transformer rewrites every reference to the app image — including the
initContainer — so the migration always matches the deployed build. The app container only starts
after the migration exits 0, so a failed migration leaves the new pod in Init and the previous
ReplicaSet keeps serving — a broken migration never goes live.

```yaml
spec:
  template:
    spec:
      initContainers:
        - name: migrate
          image: ghcr.io/<owner>/myapp
          command: ["<migrate cmd>"]
          envFrom:
            - secretRef: { name: myapp-app }   # same DB creds / DATABASE_URL as the app
      containers:
        - name: myapp
          image: ghcr.io/<owner>/myapp
          # ...
```

Two requirements:

- The migration tool must be **idempotent and take a lock** (it no-ops when the schema is current
  and serializes concurrent runs). Then extra replicas and pod restarts are safe.
- The migrator and migration files must exist **in the runtime image**. A minimal/standalone
  runtime image often omits dev tooling and source, so bundle a self-contained migrator at build
  time and copy it plus the migration files into the final stage. Example (Drizzle + a Next.js
  standalone image): `bun build ./src/lib/db/migrate.ts --target node --outfile migrate.mjs` in the
  build stage, then `COPY` `migrate.mjs` and the `drizzle/` folder into the runner; the
  initContainer runs `node migrate.mjs`.

For long-running or data-backfill migrations that should not gate pod readiness, use a Kubernetes
`Job` rendered into the overlay (named per image tag, with `ttlSecondsAfterFinished`) instead of an
initContainer. This adds ordering and cleanup concerns, so prefer the initContainer until a
migration actually needs it.

## Releasing and promotion

- dev is continuous: every merge to `main` deploys that commit's SHA, no action needed.
- To cut a version, publish a **GitHub Release** with tag `vX.Y.Z` (the Release creates the git
  tag). CI builds `ghcr.io/<owner>/<app>:vX.Y.Z` and deploys it to **uat** automatically.
- To promote to **prod**, run the `promote` workflow via "Run workflow" (workflow_dispatch) with
  `env=prod` and `version=vX.Y.Z`. Prod is always this deliberate manual step.
- **Rollback** is the same `promote` run with an older version (e.g. `env=prod`, `version=v0.9.0`).

Each deploy pins the exact image tag into the env overlay and commits; Flux rolls it out. Because
the version tag is immutable in GHCR, promoting and rolling back always ship the identical image
that was validated in uat.

## Deploy notifications

Every app's Flux Kustomization posts to Slack on both a successful deploy and a failure — no
per-app setup, the registration is labelled `app.kubernetes.io/part-of: apps` and a single
cluster Alert (`gitops/infrastructure/configs/notifications.yaml`) watches it. See MAINTENANCE.md
("Flux notifications") for the webhook seed and how to change scope/severity.
