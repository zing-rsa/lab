# /hetzner/network

Hetzner-specific provisioning for the network used to run the lab
- Hetzner network primitives
- Bastion server
- Bastion firewall to ip lock access

# Notes: 
- SSH keys registered here are used throughout(via outputs/data) to access bastion, and cluster nodes

# Dependencies
- `../../bootstrap`
- Env vars:
    - `TF_VAR_lab_hcloud_token` - Hetzner API token
    - `TF_VAR_home_ip` - IP you want to allow through firewall(e.g. 1.2.3.4/32)