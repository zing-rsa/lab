# Flux bootstrap: the handoff from Terraform to GitOps. After this, everything in the
# repo's gitops/ tree (platform add-ons + apps) is reconciled by Flux, and changes are
# made by committing to main rather than by Terraform.
#
# Auth model: a repo-scoped SSH deploy key (not an account PAT). Terraform generates the
# keypair, registers the public half as a deploy key via the github provider, and hands
# the private half to the flux provider. flux_bootstrap_git uses it to push the initial
# manifests (needs write), and Flux stores it in-cluster to pull thereafter.
resource "tls_private_key" "flux" {
  algorithm   = "ECDSA"
  ecdsa_curve = "P256"
}

resource "github_repository_deploy_key" "flux" {
  title      = "flux-${var.github_repository}"
  repository = var.github_repository
  key        = tls_private_key.flux.public_key_openssh
  # Write access is required so the bootstrap can push the initial flux-system manifests.
  read_only = false
}

# Installs Flux v2.8.8 (bundled with provider 1.8.x via embedded_manifests) and commits
# gotk-components + sync manifests to <flux_path>/flux-system on main. Depends on the CCM
# so Flux's own pods can schedule (the uninitialized taint must be cleared first).
resource "flux_bootstrap_git" "this" {
  path               = var.flux_path
  embedded_manifests = true

  depends_on = [
    github_repository_deploy_key.flux,
    helm_release.hccm,
  ]
}
