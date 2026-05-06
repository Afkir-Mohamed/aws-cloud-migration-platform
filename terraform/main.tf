# main.tf
# Root module - wires together VPC, EKS, and IAM modules
# for the cloud migration platform

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.0"
    }
  }

  # Remote state: stored in S3 with DynamoDB locking
  # Prevents two engineers running terraform apply simultaneously
  # and corrupting the state file
  backend "s3" {
    bucket         = "sre-lab-terraform-state"
    key            = "aws-cloud-migration-platform/terraform.tfstate"
    region         = "eu-west-1"
    dynamodb_table = "terraform-state-lock"
    encrypt        = true
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "aws-cloud-migration-platform"
      Environment = var.environment
      ManagedBy   = "terraform"
      Owner       = "sre-team"
    }
  }
}

# ── VPC ─────────────────────────────────────────────────────────
module "vpc" {
  source = "./modules/vpc"

  project_name       = var.project_name
  environment        = var.environment
  vpc_cidr           = var.vpc_cidr
  availability_zones = var.availability_zones
  private_subnets    = var.private_subnets
  public_subnets     = var.public_subnets
}

# ── EKS ─────────────────────────────────────────────────────────
module "eks" {
  source = "./modules/eks"

  project_name       = var.project_name
  environment        = var.environment
  cluster_version    = var.eks_cluster_version
  vpc_id             = module.vpc.vpc_id
  private_subnet_ids = module.vpc.private_subnet_ids
  node_instance_type = var.node_instance_type
  node_desired_size  = var.node_desired_size
  node_min_size      = var.node_min_size
  node_max_size      = var.node_max_size
}

# ── IAM ─────────────────────────────────────────────────────────
module "iam" {
  source = "./modules/iam"

  project_name      = var.project_name
  environment       = var.environment
  eks_cluster_arn   = module.eks.cluster_arn
  eks_oidc_issuer   = module.eks.oidc_issuer
}
