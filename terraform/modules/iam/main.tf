# modules/iam/main.tf
# IAM roles following least-privilege principle
# Uses IRSA (IAM Roles for Service Accounts) so pods
# get temporary credentials - no hardcoded keys anywhere

locals {
  oidc_provider = replace(var.eks_oidc_issuer, "https://", "")
}

# ── Migration Team Role ──────────────────────────────────────────
# Read-only access to most services, write access to migration targets
resource "aws_iam_role" "migration_team" {
  name = "${var.project_name}-${var.environment}-migration-team"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Allow EKS pods to assume this role via IRSA
        Effect = "Allow"
        Principal = {
          Federated = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/${local.oidc_provider}"
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.oidc_provider}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })
}

data "aws_caller_identity" "current" {}

# Custom policy: only what the migration team actually needs
resource "aws_iam_policy" "migration_team" {
  name        = "${var.project_name}-${var.environment}-migration-policy"
  description = "Least-privilege policy for migration team workloads"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadAccess"
        Effect = "Allow"
        Action = [
          "ec2:Describe*",
          "eks:DescribeCluster",
          "eks:ListClusters",
          "s3:GetObject",
          "s3:ListBucket",
          "cloudwatch:GetMetricData",
          "cloudwatch:ListMetrics",
          "logs:DescribeLogGroups",
          "logs:GetLogEvents"
        ]
        Resource = "*"
      },
      {
        Sid    = "EKSDeployAccess"
        Effect = "Allow"
        Action = [
          "eks:DescribeNodegroup",
          "eks:ListNodegroups",
          "eks:AccessKubernetesApi"
        ]
        Resource = var.eks_cluster_arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "migration_team" {
  role       = aws_iam_role.migration_team.name
  policy_arn = aws_iam_policy.migration_team.arn
}

# ── SRE Read-Only Role ───────────────────────────────────────────
# For monitoring and observability - read everything, change nothing
resource "aws_iam_role" "sre_readonly" {
  name = "${var.project_name}-${var.environment}-sre-readonly"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Federated = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/${local.oidc_provider}"
      }
      Action = "sts:AssumeRoleWithWebIdentity"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "sre_readonly" {
  role       = aws_iam_role.sre_readonly.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}
