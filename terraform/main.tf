data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

data "aws_availability_zones" "available" {
  state = "available"
}

# GitHub webhook source ranges
data "http" "github_meta" {
  url             = "https://api.github.com/meta"
  request_headers = { Accept = "application/vnd.github+json" }
}

locals {
  github_hooks = [for c in jsondecode(data.http.github_meta.response_body).hooks : c if !strcontains(c, ":")]

  servers = {
    ci    = { type = "t3.large", disk = 50 }
    sonar = { type = "t3.medium", disk = 30 }
    k8s   = { type = "t3.large", disk = 40 }
  }
}

resource "aws_vpc" "main" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_hostnames = true
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
}

resource "aws_subnet" "public" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.20.1.0/24"
  availability_zone = data.aws_availability_zones.available.names[0]
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_security_group" "server" {
  for_each    = local.servers
  name        = "${var.project}-${each.key}"
  description = "Security group for ${each.key}"
  vpc_id      = aws_vpc.main.id
}

resource "aws_vpc_security_group_egress_rule" "all" {
  for_each          = local.servers
  security_group_id = aws_security_group.server[each.key].id
  description       = "Outbound for packages, registries and SSM"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_ingress_rule" "github_webhook" {
  for_each          = toset(local.github_hooks)
  security_group_id = aws_security_group.server["ci"].id
  description       = "GitHub webhook"
  ip_protocol       = "tcp"
  from_port         = 8080
  to_port           = 8080
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_ingress_rule" "internal" {
  for_each = {
    ci_to_sonar = { from = "ci", to = "sonar", port = 9000 }
    sonar_to_ci = { from = "sonar", to = "ci", port = 8080 }
    ci_to_k8s   = { from = "ci", to = "k8s", port = 22 }
  }
  security_group_id            = aws_security_group.server[each.value.to].id
  referenced_security_group_id = aws_security_group.server[each.value.from].id
  description                  = each.key
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}

resource "aws_vpc_security_group_ingress_rule" "app" {
  for_each          = toset(var.app_allowed_cidrs)
  security_group_id = aws_security_group.server["k8s"].id
  description       = "Application NodePort"
  ip_protocol       = "tcp"
  from_port         = 30080
  to_port           = 30080
  cidr_ipv4         = each.value
}

resource "aws_iam_role" "ssm" {
  name = "${var.project}-ssm"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ssm" {
  name = "${var.project}-ssm"
  role = aws_iam_role.ssm.name
}

resource "aws_key_pair" "admin" {
  key_name   = "${var.project}-admin"
  public_key = var.admin_public_key
}

resource "aws_instance" "server" {
  for_each                    = local.servers
  ami                         = data.aws_ssm_parameter.ubuntu.value
  instance_type               = each.value.type
  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.server[each.key].id]
  iam_instance_profile        = aws_iam_instance_profile.ssm.name
  key_name                    = aws_key_pair.admin.key_name
  associate_public_ip_address = true

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = each.value.disk
    encrypted   = true
  }

  lifecycle {
    ignore_changes = [ami]
  }

  tags = { Name = "${var.project}-${each.key}" }
}

# Stable address for the webhook and the application
resource "aws_eip" "public" {
  for_each = toset(["ci", "k8s"])
  instance = aws_instance.server[each.key].id
  domain   = "vpc"
}
