# hcloud CSI driver: dynamically provisions Hetzner Cloud Volumes as Kubernetes
# PersistentVolumes (create/attach/detach/mount). Reuses the same kube-system "hcloud"
# secret as the CCM (token key). Without it the cluster has no persistent storage, so
# anything stateful (Vault, CloudNativePG, observability) has nowhere durable to write.
#
# Creates one default StorageClass "hcloud-volumes" (reclaimPolicy Delete). A second
# Retain class can be added later for data we don't want destroyed with the PVC (DBs).
resource "helm_release" "hcloud_csi" {
  name       = "hcloud-csi"
  namespace  = "kube-system"
  repository = "https://charts.hetzner.cloud"
  chart      = "hcloud-csi"
  version    = var.csi_chart_version

  values = [yamlencode({
    storageClasses = [
      {
        name                = "hcloud-volumes"
        defaultStorageClass = true
        reclaimPolicy       = "Delete"
      }
    ]
  })]

  # Needs the token secret and CCM-initialised nodes (providerID / topology labels).
  depends_on = [kubernetes_secret.hcloud, helm_release.hccm]
}
