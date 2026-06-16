# Bootstrap secret-zero for the GitOps-managed DNS/cert stack. These are provider-specific
# (Cloudflare), so they live in Terraform rather than the portable gitops/ tree, and they
# pre-date Vault (which will take them over later). One token, one secret per namespace
# (secrets are namespace-scoped, both controllers need their own copy).
#
# Terraform owns these two namespaces; the gitops manifests should target the existing
# namespaces (do not redeclare them) to avoid field-manager ownership conflicts with Flux.
resource "kubernetes_namespace" "cert_manager" {
  metadata {
    name   = var.cert_manager_namespace
    labels = { "app.kubernetes.io/managed-by" = "terraform-platform" }
  }
}

resource "kubernetes_namespace" "external_dns" {
  metadata {
    name   = var.external_dns_namespace
    labels = { "app.kubernetes.io/managed-by" = "terraform-platform" }
  }
}

resource "kubernetes_secret" "cloudflare_cert_manager" {
  metadata {
    name      = "cloudflare-api-token"
    namespace = kubernetes_namespace.cert_manager.metadata[0].name
  }
  data = { api-token = var.cloudflare_api_token }
  type = "Opaque"
}

resource "kubernetes_secret" "cloudflare_external_dns" {
  metadata {
    name      = "cloudflare-api-token"
    namespace = kubernetes_namespace.external_dns.metadata[0].name
  }
  data = { api-token = var.cloudflare_api_token }
  type = "Opaque"
}
