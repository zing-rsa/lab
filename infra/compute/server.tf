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

    IMDS_TOKEN=$(curl -sX PUT "http://169.254.169.254/latest/api/token" \
      -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
    PUBLIC_IP=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" \
      http://169.254.169.254/latest/meta-data/public-ipv4)

    curl -sfL https://get.k3s.io | K3S_TOKEN="$TOKEN" sh -s - server \
      --disable traefik \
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
