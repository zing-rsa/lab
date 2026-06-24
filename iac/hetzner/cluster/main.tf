#region PROVIDERS
# These providers talk to the cluster through a local kubeconfig whose server is 127.0.0.1:6443(The cluster API has no public endpoint). 
# Read more in the README
provider "kubernetes" {
  config_path = pathexpand(var.kubeconfig_path)
}

provider "helm" {
  kubernetes {
    config_path = pathexpand(var.kubeconfig_path)
  }
}

provider "flux" {
  kubernetes = {
    config_path = pathexpand(var.kubeconfig_path)
  }
  git = {
    url = "ssh://git@github.com/${var.github_owner}/${var.github_repository}.git"
    ssh = {
      username    = "git"
      # NOTE: created manually(ssh keygen) and registered manually as a repository deploy key on the repo
      private_key = var.lab_flux_ssh_private_key
    }
  }
}
#endregion


#region SECRETS

# Secret-zero: the hcloud API token, consumed by the CCM from the conventional kube-system "hcloud" secret.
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

#region NAMESPACES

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
#endregion

# TODO: ideally we remove this requirement(move secrets management entirely to vault)
resource "kubernetes_secret" "cloudflare_cert_manager" {
  metadata {
    name      = "cloudflare-api-token"
    namespace = kubernetes_namespace.cert_manager.metadata[0].name
  }
  data = { api-token = var.lab_cloudflare_api_token }
  type = "Opaque"
}

resource "kubernetes_secret" "cloudflare_external_dns" {
  metadata {
    name      = "cloudflare-api-token"
    namespace = kubernetes_namespace.external_dns.metadata[0].name
  }
  data = { api-token = var.lab_cloudflare_api_token }
  type = "Opaque"
}


#endregion


#region CCM

# Clears the uninitialized taint(from cloud-provider=external), sets providerIDs and node addresses; unblocks normal pod scheduling.
# HCLOUD_LOAD_BALANCERS_* keeps the provider coupling here instead of in the portable gitops/ tree
# use-private-ip is required because the nodes are private-only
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
#endregion


#region AUTOSCALER

# This is bootstrapped by terraform because it must exist in order for the worker pool to spin up. 
# Pods are pinned to the control plane so it is always scheduled and can spin the worker pool on bootstrap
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

    # Pin to the stable control-plane nodes (k3s labels servers with this role) and tolerate their taint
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
      HCLOUD_PUBLIC_IPV4 = "false"
      HCLOUD_PUBLIC_IPV6 = "false"
      HCLOUD_CLOUD_INIT = base64encode(templatefile("${path.module}/cloud-init/autoscaler-agent.yaml.tftpl", {
        k3s_version         = data.terraform_remote_state.compute.outputs.k3s_version
        token               = data.terraform_remote_state.compute.outputs.k3s_token
        first_cp_ip         = data.terraform_remote_state.compute.outputs.first_server_ip
        ssh_authorized_keys = data.terraform_remote_state.network.outputs.ssh_public_keys
      }))
    }
  })]

  # Needs the token secret and the CCM: the CCM both lets this pod's node initialise and
  # initialises the workers this creates (clears the taint, sets providerID + private IP).
  depends_on = [kubernetes_secret.hcloud, helm_release.hccm]
}
#endregion


#region FLUX
resource "flux_bootstrap_git" "this" {
  path               = var.flux_path
  embedded_manifests = true

  # Depends on the CCM (so the uninitialized taint is cleared first) and on the autoscaler:
  # Flux's pods don't tolerate the control-plane taint, so they need a worker to land on
  depends_on = [helm_release.hccm, helm_release.cluster_autoscaler]
}
#endregion
