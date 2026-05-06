# modules/vpc/main.tf
# Creates a production-grade VPC with:
# - Public subnets (for load balancers)
# - Private subnets (for EKS nodes - never directly internet-accessible)
# - NAT Gateway (allows private nodes to reach internet for updates)
# - Internet Gateway (allows public subnets to reach internet)

# ── VPC ─────────────────────────────────────────────────────────
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name = "${var.project_name}-${var.environment}-vpc"
    # These tags are required for EKS to discover subnets automatically
    "kubernetes.io/cluster/${var.project_name}-${var.environment}" = "shared"
  }
}

# ── Internet Gateway ─────────────────────────────────────────────
# Allows resources in public subnets to reach the internet
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-${var.environment}-igw"
  }
}

# ── Public Subnets ───────────────────────────────────────────────
# One per availability zone for high availability
# Used for: load balancers, NAT gateways, bastion hosts
resource "aws_subnet" "public" {
  count             = length(var.availability_zones)
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.public_subnets[count.index]
  availability_zone = var.availability_zones[count.index]

  # Instances in public subnets get a public IP automatically
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.project_name}-${var.environment}-public-${count.index + 1}"
    Tier = "public"
    # Required for AWS Load Balancer Controller to find public subnets
    "kubernetes.io/role/elb" = "1"
  }
}

# ── Private Subnets ──────────────────────────────────────────────
# One per availability zone for high availability
# Used for: EKS worker nodes, RDS databases
# No direct internet access - traffic goes through NAT Gateway
resource "aws_subnet" "private" {
  count             = length(var.availability_zones)
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnets[count.index]
  availability_zone = var.availability_zones[count.index]

  tags = {
    Name = "${var.project_name}-${var.environment}-private-${count.index + 1}"
    Tier = "private"
    # Required for AWS Load Balancer Controller to find private subnets
    "kubernetes.io/role/internal-elb" = "1"
  }
}

# ── Elastic IP for NAT Gateway ───────────────────────────────────
# NAT Gateway needs a static public IP
resource "aws_eip" "nat" {
  domain = "vpc"

  tags = {
    Name = "${var.project_name}-${var.environment}-nat-eip"
  }
}

# ── NAT Gateway ──────────────────────────────────────────────────
# Sits in a public subnet, allows private subnet resources
# to initiate outbound connections (e.g. pulling container images)
# but blocks inbound connections from the internet
resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id

  tags = {
    Name = "${var.project_name}-${var.environment}-nat"
  }

  depends_on = [aws_internet_gateway.main]
}

# ── Route Tables ─────────────────────────────────────────────────
# Public route table: sends internet traffic to Internet Gateway
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-public-rt"
  }
}

# Private route table: sends internet traffic to NAT Gateway
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main.id
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-private-rt"
  }
}

# Associate route tables with subnets
resource "aws_route_table_association" "public" {
  count          = length(aws_subnet.public)
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "private" {
  count          = length(aws_subnet.private)
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}
