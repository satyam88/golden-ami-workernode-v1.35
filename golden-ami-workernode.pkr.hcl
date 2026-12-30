packer {
  required_plugins {
    amazon = {
      version = ">= 1.3.0"
      source  = "github.com/hashicorp/amazon"
    }
  }
}


variable "aws_region" {
  type    = string
  default = "ap-south-1"
}

variable "eks_version" {
  type    = string
  default = "1.33"
}


source "amazon-ebs" "eks_worker" {
  region        = var.aws_region
  source_ami = "ami-0a3b1648f5deb673f"                  # populated by fetch_awseks_optimized_ami.sh
  instance_type = "t2.small"

  ami_name        = "golden-ami-eks-worker-${var.eks_version}-{{timestamp}}"
  ami_description = "Golden AMI for EKS ${var.eks_version} worker nodes"

  ssh_username = "ec2-user"

  launch_block_device_mappings {
    device_name           = "/dev/xvda"
    volume_type           = "gp2"
    volume_size           = 20
    delete_on_termination = true
    encrypted             = true
  }

  tags = {
    Name        = "golden-ami-eks-worker-${var.eks_version}"
    EKSVersion  = var.eks_version
    ManagedBy   = "packer"
    Environment = "prod"
  }
}

build {
  sources = ["source.amazon-ebs.eks_worker"]

  # 1. OS updates & security patches
  provisioner "shell" {
    inline = [
      "sudo dnf update -y --security",
      "sudo dnf clean all"
    ]
  }

  # 2. Kernel / sysctl tuning for Kubernetes
  provisioner "shell" {
    inline = [
      "sudo tee /etc/sysctl.d/99-eks.conf <<'EOF'",
      "net.ipv4.ip_forward                = 1",
      "net.bridge.bridge-nf-call-iptables = 1",
      "net.netfilter.nf_conntrack_max     = 1048576",
      "vm.max_map_count                   = 262144",
      "vm.swappiness                      = 0",
      "fs.inotify.max_user_watches        = 524288",
      "EOF",
      "sudo sysctl --system"
    ]
  }

  # 3. Load required kernel modules on boot
  provisioner "shell" {
    inline = [
      "sudo tee /etc/modules-load.d/eks.conf <<'EOF'",
      "br_netfilter",
      "overlay",
      "nf_conntrack",
      "EOF",
      "sudo modprobe br_netfilter overlay nf_conntrack"
    ]
  }

  # 4. Harden SSH
  provisioner "shell" {
    inline = [
      "sudo sed -i 's/^#*PermitRootLogin.*/PermitRootLogin no/'       /etc/ssh/sshd_config",
      "sudo sed -i 's/^#*PermitEmptyPasswords.*/PermitEmptyPasswords no/' /etc/ssh/sshd_config",
      "sudo sed -i 's/^#*X11Forwarding.*/X11Forwarding no/'           /etc/ssh/sshd_config",
      "sudo sed -i 's/^#*ClientAliveInterval.*/ClientAliveInterval 300/' /etc/ssh/sshd_config"
    ]
  }

  # 5. Install CloudWatch agent
  provisioner "shell" {
    inline = [
      "sudo dnf install -y amazon-cloudwatch-agent",
      "sudo systemctl enable amazon-cloudwatch-agent"
    ]
  }

  # 6. Ensure SSM agent is running
  provisioner "shell" {
    inline = [
      "sudo dnf install -y amazon-ssm-agent",
      "sudo systemctl enable amazon-ssm-agent"
    ]
  }

  # 7. Cleanup — wipe SSH host keys + temp files (regenerated on first boot)
  provisioner "shell" {
    inline = [
      "sudo rm -f /etc/ssh/ssh_host_*",
      "sudo rm -f /root/.ssh/authorized_keys /home/ec2-user/.ssh/authorized_keys",
      "sudo cloud-init clean --logs --seed 2>/dev/null || true",
      "sudo dnf clean all",
      "cat /dev/null | sudo tee /root/.bash_history",
      "sync"
    ]
  }

  # 8. Record the ID of the new AMI for the workflow
  post-processor "manifest" {
    output     = "packer-manifest.json"
    strip_path = true
  }
}
