resource "random_password" "k3s_token" {
  length  = 48
  special = false
}

resource "aws_ssm_parameter" "k3s_token" {
  name  = "/${var.project}/k3s/token"
  type  = "SecureString"
  value = random_password.k3s_token.result
}

resource "aws_instance" "server" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = data.terraform_remote_state.networking.outputs.public_subnet_id
  vpc_security_group_ids = [data.terraform_remote_state.networking.outputs.nodes_sg_id]
  iam_instance_profile   = aws_iam_instance_profile.node.name
  key_name               = aws_key_pair.nodes.key_name

  root_block_device {
    volume_size = 30
    volume_type = "gp3"
    encrypted   = true
  }

  # http_tokens=required enforces IMDSv2 (the node role can write Route53, so
  # block IMDSv1/SSRF credential theft). hop_limit=2 is required so in-cluster
  # controllers (external-dns, cert-manager) can reach IMDS to assume the node
  # role — a pod is one network hop from the metadata service, and the EC2
  # default of 1 silently blocks it. Applied in place (no instance replacement).
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  user_data = <<-EOF
    #!/bin/bash
    set -e

    apt-get update -y
    apt-get install -y awscli

    TOKEN=$(aws ssm get-parameter \
      --name "/${var.project}/k3s/token" \
      --with-decryption \
      --query "Parameter.Value" \
      --output text \
      --region ${var.aws_region})

    # 169.254.169.254 is a link-local address every EC2 instance can query to learn things about itself 
    # - its public IP, private IP, instance ID, the IAM role credentials, etc
    IMDS_TOKEN=$(curl -sX PUT "http://169.254.169.254/latest/api/token" \
      -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
    PUBLIC_IP=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" \
      http://169.254.169.254/latest/meta-data/public-ipv4)
    PRIVATE_IP=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" \
      http://169.254.169.254/latest/meta-data/local-ipv4)

    # --node-external-ip makes k3s advertise the public IP, so ServiceLB
    # publishes it on LoadBalancer services (and thus the Gateway status). This
    # is what lets external-dns discover the real public address to put in
    # Route53 — instead of the private node IP, which is useless in public DNS.
    # --advertise-address pins the apiserver to the PRIVATE IP. k3s otherwise
    # defaults advertise-address to node-external-ip when it's set, which makes
    # the in-cluster `kubernetes` service (10.43.0.1) point at the node's public
    # IP. On AWS an instance can't reach its own public IP (the IGW doesn't
    # hairpin), so every pod that talks to the API times out and crashloops.
    # The public IP must only be advertised to ServiceLB, not the apiserver.
    curl -sfL https://get.k3s.io | K3S_TOKEN="$TOKEN" sh -s - server \
      --disable traefik \
      --node-ip "$PRIVATE_IP" \
      --node-external-ip "$PUBLIC_IP" \
      --advertise-address "$PRIVATE_IP" \
      --tls-san "$PUBLIC_IP" \
      --tls-san "${data.terraform_remote_state.dns.outputs.k8s_api_fqdn}"
  EOF

  tags = {
    Name = "${var.project}-server"
    Role = "k3s-server"
  }
}

resource "aws_ssm_parameter" "k3s_server_ip" {
  name  = "/${var.project}/k3s/server-ip"
  type  = "String"
  value = aws_instance.server.private_ip
}

# Stable public DNS name for the k3s API. Owned here because compute owns the
# server and its public IP; the zone lives in the dns stack. Low TTL so a
# server replacement propagates quickly. The name is also baked into the
# server's TLS SAN above so kubeconfigs can verify against it.
resource "aws_route53_record" "k8s_api" {
  zone_id = data.terraform_remote_state.dns.outputs.zone_id
  name    = data.terraform_remote_state.dns.outputs.k8s_api_fqdn
  type    = "A"
  ttl     = 60
  records = [aws_instance.server.public_ip]
}
