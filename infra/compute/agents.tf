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

  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      volume_size = 30
      volume_type = "gp3"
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

    curl -sfL https://get.k3s.io | \
      K3S_URL="https://$SERVER_IP:6443" \
      K3S_TOKEN="$TOKEN" \
      sh -
  EOF
  )

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name    = "${var.project}-agent"
      Project = var.project
      Role    = "k3s-agent"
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
    key                 = "Project"
    value               = var.project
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
