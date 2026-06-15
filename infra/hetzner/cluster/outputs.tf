output "control_plane_ips" {
  value = local.control_plane_ips
}

output "worker_ips" {
  value = local.worker_ips
}

output "first_server_ip" {
  value = local.first_cp_ip
}

output "k3s_version" {
  value = var.k3s_version
}

# Consumed by the platform stack's cluster-autoscaler (via terraform_remote_state) so
# autoscaled agents can join with the same token. Sensitive: kept out of plan output.
output "k3s_token" {
  value     = random_password.k3s_token.result
  sensitive = true
}

output "kubeconfig_hint" {
  description = "How to reach the cluster (no public API endpoint; tunnel via the bastion)."
  value       = <<-EOT
    # 1. fetch kubeconfig (server stays 127.0.0.1:6443, which is in the cert SAN):
    ssh -J root@<bastion_public_ip> root@${local.first_cp_ip} 'cat /etc/rancher/k3s/k3s.yaml' > ~/.kube/zing-lab
    # 2. open tunnel (local 6443 -> first CP 6443, through the bastion):
    ssh -J root@<bastion_public_ip> -L 6443:127.0.0.1:6443 -N root@${local.first_cp_ip}
    # 3. in another shell:
    KUBECONFIG=~/.kube/zing-lab kubectl get nodes
  EOT
}

