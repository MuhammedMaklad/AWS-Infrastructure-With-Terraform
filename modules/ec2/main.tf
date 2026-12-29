data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023*-x86_64"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

locals {
  ami           = data.aws_ami.al2023.id
  instance_type = "t3.micro"

  instances = {
    auth    = { subnet_id = var.private_subnet_ids[0], name = "${var.name_prefix}-auth", public = false }
    ui      = { subnet_id = var.private_subnet_ids[1], name = "${var.name_prefix}-ui", public = false }
    weather = { subnet_id = var.private_subnet_ids[2], name = "${var.name_prefix}-weather", public = false }
    bastion = { subnet_id = var.public_subnet_ids[0], name = "${var.name_prefix}-bastion", public = true }
  }
}

# SSM instance profile — Session Manager access without SSH keys
resource "aws_iam_role" "ssm" {
  name_prefix = "${var.name_prefix}-ssm-"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "ec2.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })

  tags = { Name = "${var.name_prefix}-ec2-ssm-role" }
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ssm" {
  name_prefix = "${var.name_prefix}-ssm-"
  role        = aws_iam_role.ssm.name
}

resource "aws_instance" "this" {
  for_each = local.instances

  ami           = local.ami
  instance_type = local.instance_type
  subnet_id     = each.value.subnet_id
  key_name      = var.key_name

  vpc_security_group_ids      = [var.security_group_ids[each.key]]
  iam_instance_profile        = aws_iam_instance_profile.ssm.name
  associate_public_ip_address = each.value.public

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 20
    encrypted   = true
  }

  tags = {
    Name        = each.value.name
    Environment = var.name_prefix
  }

  depends_on = [aws_iam_role_policy_attachment.ssm]
}
