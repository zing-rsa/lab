# /hetzner/platform

Hetzner specific provisioning for k8s resources in the cluster
- Hetzner ccm (Cloud controller manager)
    - configures nodes for scheduling and autoscaling, assigns nodes a providerId
- Hetzner csi (Container Storage Interface) 
    - allows volume provisioning against object storage on hetzner. 
    - tracks pods on nodes and attached volumes to nodes as needed by the pods
- Flux 
    - Must provision flux in order to hand off the provisioning to gitops

# Dependencies
- `../cluster`
- `GITHUB_TOKEN` env var - to bootstrap flux
    - `GITHUB_TOKEN=xxx tf apply`