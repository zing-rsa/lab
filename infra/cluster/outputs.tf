output "flux_path" {
  value       = flux_bootstrap_git.this.path
  description = "Repo path Flux syncs from."
}

output "repository" {
  value       = "${var.github_owner}/${var.github_repository}"
  description = "GitOps source repository."
}
