# AWS Cloud Migration Platform

Infrastructure-as-code for a production-grade AWS platform designed
to support enterprise application migration workloads. Built with
Terraform, deployed on EKS, with a full CI pipeline for infrastructure
validation and security scanning.

## Architecture

    ┌─────────────────────────────────────────────────────┐
    │                    AWS Account                       │
    │                                                      │
    │  ┌──────────────── VPC (10.0.0.0/16) ─────────────┐ │
    │  │                                                  │ │
    │  │  ┌─────────────────┐  ┌─────────────────┐       │ │
    │  │  │  Public Subnet  │  │  Public Subnet  │       │ │
    │  │  │  eu-west-1a     │  │  eu-west-1b     │       │ │
    │  │  │  (Load Balancer)│  │  (Load Balancer)│       │ │
    │  │  └────────┬────────┘  └────────┬────────┘       │ │
    │  │           │ NAT Gateway        │                 │ │
    │  │  ┌────────▼────────┐  ┌────────▼────────┐       │ │
    │  │  │  Private Subnet │  │  Private Subnet │       │ │
    │  │  │  eu-west-1a     │  │  eu-west-1b     │       │ │
    │  │  │  (EKS Nodes)    │  │  (EKS Nodes)    │       │ │
    │  │  └─────────────────┘  └─────────────────┘       │ │
    │  └──────────────────────────────────────────────────┘ │
    │                                                      │
    │  EKS Control Plane (managed by AWS)                  │
    │  IAM Roles (IRSA - no hardcoded credentials)         │
    │  CloudWatch (control plane logs)                     │
    └─────────────────────────────────────────────────────┘

## Stack

| Layer | Technology | Purpose |
|---|---|---|
| IaC | Terraform 1.5+ | All infrastructure defined as code |
| Compute | Amazon EKS 1.29 | Kubernetes for migrated workloads |
| Networking | AWS VPC | Isolated network with public/private subnets |
| Auth | IAM + IRSA | Pod-level AWS permissions, no static credentials |
| State | S3 + DynamoDB | Remote state with locking for team use |
| CI | GitHub Actions | fmt, validate, tfsec on every push |
| Security | tfsec | Terraform misconfiguration scanning |

## Project structure

    aws-cloud-migration-platform/
    ├── terraform/
    │   ├── main.tf                  # Root module, wires everything together
    │   ├── variables.tf             # All input variables with validation
    │   ├── outputs.tf               # Cluster name, endpoints, kubectl command
    │   ├── modules/
    │   │   ├── vpc/                 # VPC, subnets, NAT gateway, route tables
    │   │   ├── eks/                 # EKS cluster, node group, OIDC provider
    │   │   └── iam/                 # Least-privilege roles, IRSA configuration
    │   └── environments/
    │       ├── dev/terraform.tfvars # Dev: t3.medium, 2 nodes
    │       └── prod/terraform.tfvars# Prod: t3.large, 3-6 nodes
    ├── ci/
    │   └── terraform-ci.yaml        # GitHub Actions pipeline
    └── docs/
        └── runbooks/                # Operational procedures

## Key design decisions

**Private subnets for EKS nodes**
Worker nodes run in private subnets with no direct internet exposure.
Outbound traffic (pulling images, updates) goes through a NAT Gateway.
This is the standard security posture for production Kubernetes on AWS.

**IRSA instead of static credentials**
Pods assume IAM roles via the OIDC provider — no AWS access keys stored
anywhere. Each service account gets only the permissions it needs.
Eliminates an entire class of credential leak incidents.

**Separate dev and prod tfvars**
Same Terraform code, different variable values per environment.
Dev uses smaller instances to reduce cost during development.
Prod uses larger instances across more nodes for availability.

**Remote state with DynamoDB locking**
State stored in S3 with server-side encryption. DynamoDB prevents two
engineers running terraform apply simultaneously and corrupting state.

**tfsec in CI**
Every push scans Terraform code for security misconfigurations —
open security groups, unencrypted storage, missing logging. Issues are
reported but set to soft_fail so the pipeline stays unblocked during
development.

## How to deploy

Requirements: AWS CLI configured, Terraform 1.5+, kubectl

    # 1. Create S3 bucket and DynamoDB table for remote state
    aws s3 mb s3://sre-lab-terraform-state --region eu-west-1
    aws dynamodb create-table \
      --table-name terraform-state-lock \
      --attribute-definitions AttributeName=LockID,AttributeType=S \
      --key-schema AttributeName=LockID,KeyType=HASH \
      --billing-mode PAY_PER_REQUEST \
      --region eu-west-1

    # 2. Initialise Terraform
    cd terraform
    terraform init

    # 3. Plan - review what will be created
    terraform plan -var-file=environments/dev/terraform.tfvars

    # 4. Apply
    terraform apply -var-file=environments/dev/terraform.tfvars

    # 5. Configure kubectl (command shown in terraform output)
    aws eks update-kubeconfig --region eu-west-1 \
      --name migration-platform-dev

## Estimated AWS costs (eu-west-1, approx. EUR)

EKS on AWS is not cheap — this is an honest breakdown to understand
what running this platform actually costs, and why destroying unused
environments is a core operational habit.

| Resource | Dev | Prod |
|---|---|---|
| EKS control plane | €0.10/hr (~€67/mo) | €0.10/hr (~€67/mo) |
| EC2 t3.medium x2 (nodes) | ~€55/mo | — |
| EC2 t3.large x3 (nodes) | — | ~€165/mo |
| NAT Gateway | ~€29/mo | ~€29/mo |
| **Total estimate** | **~€151/mo** | **~€261/mo** |

For this reason the dev environment is designed to be ephemeral —
spin up for testing, destroy when done:

    terraform destroy -var-file=environments/dev/terraform.tfvars

In a real migration project, environment cost tracking would be handled
via AWS Cost Explorer and budget alerts to prevent unexpected spend.

## Security findings (tfsec)

Running tfsec against this codebase identifies the following known
accepted risks:

- EKS public endpoint enabled: required for kubectl access from
  development machines. In production, restrict to office IP ranges
  via public_access_cidrs.
- Single NAT Gateway: cost optimisation for dev. Production should
  use one NAT Gateway per AZ for high availability.
