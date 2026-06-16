# Secret-zero: the hcloud API token, consumed by the CCM (and later the CSI driver)
# from the conventional kube-system "hcloud" secret. This token cannot live in Vault
# because Vault depends on the CCM (scheduling) and CSI (storage) it bootstraps.
resource "kubernetes_secret" "hcloud" {
  metadata {
    name      = "hcloud"
    namespace = "kube-system"
  }

  data = {
    token = var.hcloud_token
  }

  type = "Opaque"
}

# hcloud cloud-controller-manager.
#  - Clears the node.cloudprovider.kubernetes.io/uninitialized taint, sets providerIDs
#    and node addresses; this is what unblocks normal pod scheduling.
#  - Tolerates the uninitialized taint itself and uses dnsPolicy: Default (node
#    resolv.conf), so it can resolve api.hetzner.cloud before coredns schedules.
#  - networking.enabled is left OFF on purpose: enabling it adds --allocate-node-cidrs
#    (conflicts with k3s's own node-IPAM), hostNetwork, and a route controller we don't
#    want (flannel already does pod networking). We instead inject HCLOUD_NETWORK so the
#    instances controller is network-aware and reports each private-only node's private
#    IP as its InternalIP. The route controller only starts when both --allocate-node-cidrs
#    and --configure-cloud-routes are true, so leaving the former off keeps it off.
resource "helm_release" "hccm" {
  name       = "hccm"
  namespace  = "kube-system"
  repository = "https://charts.hetzner.cloud"
  chart      = "hcloud-cloud-controller-manager"
  version    = var.ccm_chart_version

  values = [yamlencode({
    networking = {
      enabled = false
    }
    env = {
      HCLOUD_NETWORK = {
        value = var.network_name
      }
    }
  })]

  depends_on = [kubernetes_secret.hcloud]
}
