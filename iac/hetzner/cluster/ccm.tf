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
#  - HCLOUD_LOAD_BALANCERS_* set cluster-wide LB defaults so the ingress Service needs no
#    Hetzner-specific annotations. This keeps the provider coupling here (the cloud-glue
#    layer) instead of in the portable gitops/ tree: location matches the nodes, and
#    use-private-ip is required because the nodes are private-only (no public IP for the
#    LB to target). Per-Service annotations still override these if ever needed.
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
      HCLOUD_LOAD_BALANCERS_LOCATION = {
        value = var.location
      }
      HCLOUD_LOAD_BALANCERS_USE_PRIVATE_IP = {
        value = "true"
      }
    }
  })]

  depends_on = [kubernetes_secret.hcloud]
}
