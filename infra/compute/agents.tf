resource "aws_launch_template" "agent" {
  name_prefix   = "${var.project}-agent-"
  image_id      = data.aws_ami.ubuntu.id
  instance_type = var.instance_type
  key_name      = aws_key_pair.nodes.key_name

  iam_instance_profile {
    name = aws_iam_instance_profile.node.name
  }

  network_interfaces {
    associate_public_ip_address = true
    security_groups             = [data.terraform_remote_state.networking.outputs.nodes_sg_id]
  }

  # Match the server: enforce IMDSv2 and allow pods (one extra hop) to reach
  # IMDS, so controllers scheduled onto an agent can also assume the node role.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      volume_size = 30
      volume_type = "gp3"
      encrypted   = true
    }
  }

  user_data = base64encode(<<-EOF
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

    until SERVER_IP=$(aws ssm get-parameter \
      --name "/${var.project}/k3s/server-ip" \
      --query "Parameter.Value" \
      --output text \
      --region ${var.aws_region} 2>/dev/null); do
      echo "Waiting for k3s server IP in SSM..."
      sleep 5
    done

    until timeout 3 bash -c "</dev/tcp/$SERVER_IP/6443" 2>/dev/null; do
      echo "Waiting for k3s API at $SERVER_IP:6443..."
      sleep 10
    done

    IMDS_TOKEN=$(curl -sX PUT "http://169.254.169.254/latest/api/token" \
      -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
    PUBLIC_IP=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" \
      http://169.254.169.254/latest/meta-data/public-ipv4)
    PRIVATE_IP=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" \
      http://169.254.169.254/latest/meta-data/local-ipv4)

    # Advertise the public IP (see server.tf) so an agent that ends up running
    # the ingress proxy also surfaces a routable address to external-dns.
    curl -sfL https://get.k3s.io | \
      K3S_URL="https://$SERVER_IP:6443" \
      K3S_TOKEN="$TOKEN" \
      INSTALL_K3S_EXEC="--node-ip $PRIVATE_IP --node-external-ip $PUBLIC_IP" \
      sh -
  EOF
  )

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "${var.project}-agent"
      Role = "k3s-agent"
    }
  }
}

resource "aws_autoscaling_group" "agents" {
  name                = "${var.project}-agents"
  vpc_zone_identifier = [data.terraform_remote_state.networking.outputs.public_subnet_id]
  min_size            = 0
  max_size            = var.max_agent_nodes
  desired_capacity    = 0

  launch_template {
    id      = aws_launch_template.agent.id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "${var.project}-agent"
    propagate_at_launch = true
  }
  tag {
    key                 = "k8s.io/cluster-autoscaler/enabled"
    value               = "true"
    propagate_at_launch = true
  }
  tag {
    key                 = "k8s.io/cluster-autoscaler/${var.project}"
    value               = "owned"
    propagate_at_launch = true
  }

  depends_on = [
    aws_ssm_parameter.k3s_token,
    aws_ssm_parameter.k3s_server_ip,
  ]
}
