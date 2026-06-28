output "flux_path" {
  description = "Repo path Flux reconciles. Add platform/apps Kustomizations under here."
  value       = var.flux_path
}

output "openbao_admin_password" {
  description = "Password for the OpenBao 'admin' userpass account (break-glass; the self-init root token is auto-revoked). Retrieve with: terraform output -raw openbao_admin_password."
  value       = random_password.openbao_admin.result
  sensitive   = true
}