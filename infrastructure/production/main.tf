###############################################################################
# Part B - Production-Ready 3-Tier Architecture
#
#   Internet -> Internet Gateway -> Application Load Balancer (public, 2 AZs)
#                                   |-- default  -> Target Group: Frontend
#                                   |-- /api/*   -> Target Group: Backend
#                                   -> private frontend / backend EC2 (2 AZs)
#                                   -> Amazon RDS MySQL (Multi-AZ, private)
#
# There are no public IP addresses on any application or database instance.
###############################################################################

data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# ---------------------------------------------------------------------------
# Networking
# ---------------------------------------------------------------------------

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${var.project}-vpc" }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = { Name = "${var.project}-igw" }
}

# Public subnets host only the ALB and the NAT gateways.
resource "aws_subnet" "public_a" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, 1)
  availability_zone       = "${var.region}a"
  map_public_ip_on_launch = true

  tags = { Name = "${var.project}-public-a", Tier = "public" }
}

resource "aws_subnet" "public_c" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, 2)
  availability_zone       = "${var.region}c"
  map_public_ip_on_launch = true

  tags = { Name = "${var.project}-public-c", Tier = "public" }
}

resource "aws_subnet" "frontend_a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 11)
  availability_zone = "${var.region}a"

  tags = { Name = "${var.project}-private-frontend-a", Tier = "private-frontend" }
}

resource "aws_subnet" "frontend_c" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 12)
  availability_zone = "${var.region}c"

  tags = { Name = "${var.project}-private-frontend-c", Tier = "private-frontend" }
}

resource "aws_subnet" "backend_a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 21)
  availability_zone = "${var.region}a"

  tags = { Name = "${var.project}-private-backend-a", Tier = "private-backend" }
}

resource "aws_subnet" "backend_c" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 22)
  availability_zone = "${var.region}c"

  tags = { Name = "${var.project}-private-backend-c", Tier = "private-backend" }
}

resource "aws_subnet" "db_a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 31)
  availability_zone = "${var.region}a"

  tags = { Name = "${var.project}-private-db-a", Tier = "private-db" }
}

resource "aws_subnet" "db_c" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 32)
  availability_zone = "${var.region}c"

  tags = { Name = "${var.project}-private-db-c", Tier = "private-db" }
}

# One NAT gateway per AZ so a single AZ failure does not break private egress.
resource "aws_eip" "nat_a" {
  domain = "vpc"
  tags   = { Name = "${var.project}-nat-eip-a" }

  depends_on = [aws_internet_gateway.main]
}

resource "aws_eip" "nat_c" {
  domain = "vpc"
  tags   = { Name = "${var.project}-nat-eip-c" }

  depends_on = [aws_internet_gateway.main]
}

resource "aws_nat_gateway" "a" {
  allocation_id = aws_eip.nat_a.id
  subnet_id     = aws_subnet.public_a.id

  tags = { Name = "${var.project}-nat-a" }

  depends_on = [aws_internet_gateway.main]
}

resource "aws_nat_gateway" "c" {
  allocation_id = aws_eip.nat_c.id
  subnet_id     = aws_subnet.public_c.id

  tags = { Name = "${var.project}-nat-c" }

  depends_on = [aws_internet_gateway.main]
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = { Name = "${var.project}-public-rt" }
}

resource "aws_route_table_association" "public_a" {
  subnet_id      = aws_subnet.public_a.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "public_c" {
  subnet_id      = aws_subnet.public_c.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private_a" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.a.id
  }

  tags = { Name = "${var.project}-private-rt-a" }
}

resource "aws_route_table_association" "frontend_a" {
  subnet_id      = aws_subnet.frontend_a.id
  route_table_id = aws_route_table.private_a.id
}

resource "aws_route_table_association" "backend_a" {
  subnet_id      = aws_subnet.backend_a.id
  route_table_id = aws_route_table.private_a.id
}

resource "aws_route_table" "private_c" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.c.id
  }

  tags = { Name = "${var.project}-private-rt-c" }
}

resource "aws_route_table_association" "frontend_c" {
  subnet_id      = aws_subnet.frontend_c.id
  route_table_id = aws_route_table.private_c.id
}

resource "aws_route_table_association" "backend_c" {
  subnet_id      = aws_subnet.backend_c.id
  route_table_id = aws_route_table.private_c.id
}

# The database tier has no route to the internet.
resource "aws_route_table" "db" {
  vpc_id = aws_vpc.main.id

  tags = { Name = "${var.project}-db-rt" }
}

resource "aws_route_table_association" "db_a" {
  subnet_id      = aws_subnet.db_a.id
  route_table_id = aws_route_table.db.id
}

resource "aws_route_table_association" "db_c" {
  subnet_id      = aws_subnet.db_c.id
  route_table_id = aws_route_table.db.id
}

# ---------------------------------------------------------------------------
# Security Groups
# ---------------------------------------------------------------------------

resource "aws_security_group" "alb" {
  name        = "${var.project}-sg-alb"
  description = "Public entry point: HTTP/HTTPS from the internet"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "HTTP from internet"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS from internet"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Forward traffic to targets inside the VPC only"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "Forward /api traffic to targets inside the VPC only"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  tags = { Name = "${var.project}-sg-alb", Tier = "edge" }
}

resource "aws_security_group" "frontend" {
  name        = "${var.project}-sg-frontend"
  description = "Private frontend: HTTP from the ALB only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "HTTP from the load balancer only"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.project}-sg-frontend", Tier = "frontend" }
}

resource "aws_security_group" "backend" {
  name        = "${var.project}-sg-backend"
  description = "Private backend API: 8080 from the ALB only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "API traffic from the load balancer only"
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.project}-sg-backend", Tier = "backend" }
}

resource "aws_security_group" "db" {
  name        = "${var.project}-sg-db"
  description = "RDS MySQL: 3306 from the backend security group only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "MySQL from the backend tier only"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.backend.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.project}-sg-db", Tier = "database" }
}

# ---------------------------------------------------------------------------
# IAM - SSM Session Manager + read access to the database secret
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ec2" {
  name               = "${var.project}-ec2-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json

  tags = { Name = "${var.project}-ec2-role" }
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

data "aws_iam_policy_document" "read_db_secret" {
  statement {
    sid       = "ReadTaskflowParameters"
    actions   = ["ssm:GetParameter", "ssm:GetParameters"]
    resources = ["arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter/taskflow/*"]
  }

  statement {
    sid       = "DecryptViaSsm"
    actions   = ["kms:Decrypt"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${var.region}.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "read_db_secret" {
  name   = "${var.project}-read-db-secret"
  role   = aws_iam_role.ec2.id
  policy = data.aws_iam_policy_document.read_db_secret.json
}

resource "aws_iam_instance_profile" "ec2" {
  name = "${var.project}-ec2-profile"
  role = aws_iam_role.ec2.name
}

# ---------------------------------------------------------------------------
# Database
# ---------------------------------------------------------------------------

resource "random_password" "db" {
  length  = 24
  special = false
}

resource "aws_ssm_parameter" "db_password" {
  name        = "/taskflow/production/db-password"
  description = "Master password for the TaskFlow production RDS instance"
  type        = "SecureString"
  value       = random_password.db.result

  tags = { Name = "${var.project}-db-password" }
}

resource "aws_db_subnet_group" "main" {
  name       = "${var.project}-db-subnets"
  subnet_ids = [aws_subnet.db_a.id, aws_subnet.db_c.id]

  tags = { Name = "${var.project}-db-subnets" }
}

resource "aws_db_instance" "main" {
  identifier             = "${var.project}-mysql"
  engine                 = "mysql"
  engine_version         = "8.0"
  instance_class         = var.db_instance_class
  allocated_storage      = 20
  max_allocated_storage  = 50
  storage_type           = "gp3"
  db_name                = "taskflow"
  username               = "taskflow"
  password               = random_password.db.result
  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.db.id]

  publicly_accessible     = false
  multi_az                = true
  backup_retention_period = 1
  skip_final_snapshot     = true
  deletion_protection     = false
  apply_immediately       = true

  tags = { Name = "${var.project}-mysql", Tier = "database" }
}

# ---------------------------------------------------------------------------
# Compute - private frontend and backend, two AZs each
# ---------------------------------------------------------------------------

resource "aws_instance" "backend" {
  count                  = 2
  ami                    = data.aws_ami.al2023.id
  instance_type          = var.instance_type
  subnet_id              = [aws_subnet.backend_a.id, aws_subnet.backend_c.id][count.index]
  vpc_security_group_ids = [aws_security_group.backend.id]
  iam_instance_profile   = aws_iam_instance_profile.ec2.name

  user_data = templatefile("${path.module}/user_data/backend.sh.tpl", {
    db_host    = aws_db_instance.main.address
    db_name    = "taskflow"
    db_user    = "taskflow"
    ssm_param  = aws_ssm_parameter.db_password.name
    aws_region = var.region
    app_py     = file("${path.module}/app/backend.py")
  })

  user_data_replace_on_change = true

  tags = {
    Name = "${var.project}-backend-${count.index + 1}"
    Tier = "backend"
  }

  depends_on = [
    aws_nat_gateway.a,
    aws_nat_gateway.c,
    aws_route_table_association.backend_a,
    aws_route_table_association.backend_c,
    aws_ssm_parameter.db_password,
  ]
}

resource "aws_instance" "frontend" {
  count                  = 2
  ami                    = data.aws_ami.al2023.id
  instance_type          = var.instance_type
  subnet_id              = [aws_subnet.frontend_a.id, aws_subnet.frontend_c.id][count.index]
  vpc_security_group_ids = [aws_security_group.frontend.id]
  iam_instance_profile   = aws_iam_instance_profile.ec2.name

  user_data = templatefile("${path.module}/user_data/frontend.sh.tpl", {
    index_html = file("${path.module}/app/index.html")
  })

  user_data_replace_on_change = true

  tags = {
    Name = "${var.project}-frontend-${count.index + 1}"
    Tier = "frontend"
  }

  depends_on = [
    aws_nat_gateway.a,
    aws_nat_gateway.c,
    aws_route_table_association.frontend_a,
    aws_route_table_association.frontend_c,
  ]
}

# ---------------------------------------------------------------------------
# Application Load Balancer
# ---------------------------------------------------------------------------

resource "aws_lb" "main" {
  name               = "${var.project}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = [aws_subnet.public_a.id, aws_subnet.public_c.id]

  enable_deletion_protection = false
  idle_timeout               = 60

  tags = { Name = "${var.project}-alb", Tier = "edge" }
}

resource "aws_lb_target_group" "frontend" {
  name                 = "${var.project}-tg-frontend"
  port                 = 80
  protocol             = "HTTP"
  vpc_id               = aws_vpc.main.id
  deregistration_delay = 15

  health_check {
    enabled             = true
    path                = "/"
    port                = "traffic-port"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = { Name = "${var.project}-tg-frontend" }
}

resource "aws_lb_target_group" "backend" {
  name                 = "${var.project}-tg-backend"
  port                 = 8080
  protocol             = "HTTP"
  vpc_id               = aws_vpc.main.id
  deregistration_delay = 15

  health_check {
    enabled             = true
    path                = "/api/health"
    port                = "traffic-port"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = { Name = "${var.project}-tg-backend" }
}

resource "aws_lb_target_group_attachment" "frontend" {
  count            = 2
  target_group_arn = aws_lb_target_group.frontend.arn
  target_id        = aws_instance.frontend[count.index].id
  port             = 80
}

resource "aws_lb_target_group_attachment" "backend" {
  count            = 2
  target_group_arn = aws_lb_target_group.backend.arn
  target_id        = aws_instance.backend[count.index].id
  port             = 8080
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.frontend.arn
  }

  tags = { Name = "${var.project}-http-listener" }
}

# Path-based routing keeps the frontend and backend in separate target groups.
resource "aws_lb_listener_rule" "api" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 10

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.backend.arn
  }

  condition {
    path_pattern {
      values = ["/api/*"]
    }
  }

  tags = { Name = "${var.project}-api-rule" }
}
