# cluster-autoscaler (official hcloud provider). Lives in the platform stack rather than
# gitops/ because it is provider-specific cloud glue (like CCM/CSI) and is tightly coupled
# to the cluster: it creates real Hetzner servers that must join k3s, so it needs the join
# token + endpoint (from the cluster stack's state) and a cloud-init for new nodes.
#
# New nodes are private-only (HCLOUD_PUBLIC_IPV4/6=false), attached to the cluster network
# (HCLOUD_NETWORK) so they get egress via the existing 0.0.0.0/0 -> bastion route, and join
# with the autoscaler-agent cloud-init (DHCP, no static IP). They only manage the pool the
# autoscaler owns; the static CP/worker nodes are untouched.
resource "helm_release" "cluster_autoscaler" {
  name       = "cluster-autoscaler"
  namespace  = "kube-system"
  repository = "https://kubernetes.github.io/autoscaler"
  chart      = "cluster-autoscaler"
  version    = var.autoscaler_chart_version

  values = [yamlencode({
    cloudProvider = "hetzner"

    autoscalingGroups = [{
      name         = var.autoscaler_pool_name
      minSize      = var.autoscaler_min
      maxSize      = var.autoscaler_max
      instanceType = var.autoscaler_instance_type
      region       = var.location
    }]

    extraEnvSecrets = {
      HCLOUD_TOKEN = {
        name = "hcloud"
        key  = "token"
      }
    }

    extraEnv = {
      HCLOUD_IMAGE       = var.image
      HCLOUD_NETWORK     = var.network_name
      HCLOUD_SSH_KEY     = var.autoscaler_ssh_key
      HCLOUD_PUBLIC_IPV4 = "false"
      HCLOUD_PUBLIC_IPV6 = "false"
      HCLOUD_CLOUD_INIT = base64encode(templatefile("${path.module}/cloud-init/autoscaler-agent.yaml.tftpl", {
        k3s_version = data.terraform_remote_state.cluster.outputs.k3s_version
        token       = data.terraform_remote_state.cluster.outputs.k3s_token
        first_cp_ip = data.terraform_remote_state.cluster.outputs.first_server_ip
      }))
    }
  })]

  # Needs the token secret and CCM-initialised nodes (so its pod schedules and the nodes
  # it creates get initialised).
  depends_on = [kubernetes_secret.hcloud, helm_release.hccm]
}
