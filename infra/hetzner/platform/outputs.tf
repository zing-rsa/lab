output "flux_path" {
  description = "Repo path Flux reconciles. Add platform/apps Kustomizations under here."
  value       = var.flux_path
}

output "verify_hint" {
  description = "How to confirm the CCM initialised the nodes (run with the tunnel open)."
  value       = <<-EOT
    # nodes should lose the uninitialized taint and gain a hcloud:// providerID:
    KUBECONFIG=${var.kubeconfig_path} kubectl get nodes -o wide
    KUBECONFIG=${var.kubeconfig_path} kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.providerID}{"\n"}{end}'
    # CCM logs:
    KUBECONFIG=${var.kubeconfig_path} kubectl -n kube-system logs -l app.kubernetes.io/name=hcloud-cloud-controller-manager
  EOT
}
