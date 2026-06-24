# cluster-autoscaler (official hcloud provider). Lives in the cluster stack (alongside the
# CCM) because it is provider-specific cloud glue tightly coupled to the cluster: it creates
# real Hetzner servers that must join k3s, so it needs the join token + endpoint + version
# (from the compute stack's state, via data.tf) and a cloud-init for new nodes.
#
# It owns EVERY worker node — there are no static workers. New nodes are private-only
# (HCLOUD_PUBLIC_IPV4/6=false), attached to the cluster network (HCLOUD_NETWORK) so they get
# egress via the existing 0.0.0.0/0 -> bastion route, and join with the autoscaler-agent
# cloud-init (DHCP, no static IP). The pool runs from min (kept >=1 so a schedulable worker
# is always warm) up to max under scheduling pressure.
#
# Scheduling: this is PINNED to the control plane (nodeSelector on the control-plane role +
# a toleration for the CriticalAddonsOnly=true:NoExecute taint), not merely allowed there.
# The control-plane nodes are the only stable, non-ephemeral nodes — every worker is
# autoscaled and can be scaled down or die. If this pod were free to land on a worker, a
# toleration alone would let the scheduler do so, and that worker's death would take down the
# one controller responsible for recovering the cluster (it would eventually fall back to the
# CP, but only after an outage window). Pinning keeps it on a CP node always; draining one CP
# just moves it to another. It also must run here on a fresh cluster (zero workers) to
# bootstrap the first worker. The chart has NO default tolerations, so we set one explicitly
# (operator Exists also covers the NoExecute effect). Everything else stays pending until
# this provisions a worker.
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

    # Pin to the stable control-plane nodes (k3s labels servers with this role) and tolerate
    # their taint, so this never rides an ephemeral worker. See the header comment.
    nodeSelector = {
      "node-role.kubernetes.io/control-plane" = "true"
    }
    tolerations = [{
      key      = "CriticalAddonsOnly"
      operator = "Exists"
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
        k3s_version = data.terraform_remote_state.compute.outputs.k3s_version
        token       = data.terraform_remote_state.compute.outputs.k3s_token
        first_cp_ip = data.terraform_remote_state.compute.outputs.first_server_ip
      }))
    }
  })]

  # Needs the token secret and the CCM: the CCM both lets this pod's node initialise and
  # initialises the workers this creates (clears the taint, sets providerID + private IP).
  depends_on = [kubernetes_secret.hcloud, helm_release.hccm]
}
