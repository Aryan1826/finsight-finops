# FinSight Lifecycle Automation — Phase 1A: Terraform State Separation Audit

> **AUDIT & PLANNING COMPLIANCE DECLARATION:**  
> This document is an **audit and planning deliverable only**. In strict accordance with the safety rules:
>
> - No `terraform apply`, `destroy`, `import`, `state mv`, `state rm`, `state push`, or `state pull` commands were executed.
> - No AWS CLI commands were executed.
> - No AWS infrastructure was accessed, modified, created, or deleted.
> - No Terraform state files were modified.
> - No existing repository code or workflow files were altered.

---

## 1. Current Terraform Architecture

The FinSight FinOps tool repository contains an infrastructure-as-code layout implemented with Terraform >= 1.10 targeting AWS region **`sa-east-1` (São Paulo)**.

### 1.1 Existing Layout Overview

```
terraform/
├── bootstrap/                     # Dedicated Terraform Backend Bootstrapper (Separate Local State)
│   ├── main.tf                    # S3 bucket, versioning, AES256 SSE, public access block
│   ├── variables.tf               # Region variable
│   ├── terraform.tfvars           # region = "sa-east-1"
│   └── terraform.tfstate          # Local state tracking bootstrap S3 bucket
├── modules/                       # Reusable infrastructure modules
│   ├── alb/                       # Application Load Balancer, Listener, Target Group, Security Group
│   ├── ecr/                       # Amazon ECR private repository (Immutable tags)
│   ├── ecs/                       # ECS Cluster, Task Definition, Fargate Service, CloudWatch Log Group
│   ├── github-oidc/               # GitHub OIDC Provider, IAM Role, and 9 deployment policies
│   ├── iam/                       # ECS Task Execution Role & ECS Task Role
│   └── vpc/                       # VPC (/16), 2x Public Subnets, 2x Private Subnets, IGW, NAT Gateway, EIP
├── root/                          # Current Root Terraform Project (Single Monolithic Remote State)
│   ├── .terraform/                # Initialized backend cache pointing to S3
│   ├── main.tf                    # Instantiates all 6 modules above in a single state
│   ├── output.tf                  # Exports VPC IDs, Roles, ALB URL, Cluster & Service names
│   ├── variables.tf               # region, vpc_cidr, image_tag
│   ├── terraform.tfvars           # region = "sa-east-1"
│   └── terraform.tfstate          # 0 bytes (managed remotely in S3)
└── provider.tf                    # Legacy/standalone root provider (profile = "anna", region = "sa-east-1")
```

### 1.2 Current Operational Characteristics

- **Root Directory:** `terraform/root`
- **Active CI/CD Workflow:** `.github/workflows/deploy.yml` sets `TF_DIR: terraform/root` and targets this monolithic directory on every push to `main`.
- **Target Workload:** Streamlit application running on AWS Fargate in private subnets, receiving traffic through an internet-facing Application Load Balancer on port 80 forwarding to container port 8501.

---

## 2. Complete Resource Inventory

Every Terraform resource across the entire repository has been inspected, categorized, and mapped with its dependencies, estimated monthly cost in `sa-east-1`, and retention recommendation.

### 2.1 Categorization Definitions

- **`BOOTSTRAP`**: Core backend infrastructure that hosts Terraform state files. Permanent, never destroyed.
- **`FOUNDATION`**: Long-lived resources providing identity, authentication, images, and base security. Must survive application idle mode.
- **`APPLICATION`**: Ephemeral, cost-generating infrastructure that can be destroyed during idle periods and restored idempotently.
- **`CONDITIONAL RETENTION`**: Data-bearing or stateful resources requiring retention evaluation (e.g., logs, backups).
- **`NEEDS REVIEW`**: Redundant, duplicate, or dangling configuration elements requiring cleanup.

### 2.2 Comprehensive Resource Table

| Resource Address                                                             | AWS Resource                                         | Category                | Estimated Cost (sa-east-1) | Keep or Destroy          | Dependencies                                                                                                                          |
| :--------------------------------------------------------------------------- | :--------------------------------------------------- | :---------------------- | :------------------------- | :----------------------- | :------------------------------------------------------------------------------------------------------------------------------------ |
| **`aws_s3_bucket.terraform_state`**                                          | `aws_s3_bucket`                                      | `BOOTSTRAP`             | < $0.05 / mo               | **KEEP** (Permanent)     | None                                                                                                                                  |
| **`aws_s3_bucket_versioning.terraform_state`**                               | `aws_s3_bucket_versioning`                           | `BOOTSTRAP`             | $0.00                      | **KEEP** (Permanent)     | `aws_s3_bucket.terraform_state`                                                                                                       |
| **`aws_s3_bucket_server_side_encryption_configuration.terraform_state`**     | `aws_s3_bucket_server_side_encryption_configuration` | `BOOTSTRAP`             | $0.00                      | **KEEP** (Permanent)     | `aws_s3_bucket.terraform_state`                                                                                                       |
| **`aws_s3_bucket_public_access_block.terraform_state`**                      | `aws_s3_bucket_public_access_block`                  | `BOOTSTRAP`             | $0.00                      | **KEEP** (Permanent)     | `aws_s3_bucket.terraform_state`                                                                                                       |
| **`module.ecr.aws_ecr_repository.this`**                                     | `aws_ecr_repository`                                 | `FOUNDATION`            | ~$0.10 / GB-mo (< $0.20)   | **KEEP** (Survives Idle) | None                                                                                                                                  |
| **`module.iam.aws_iam_role.execution`**                                      | `aws_iam_role`                                       | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | None                                                                                                                                  |
| **`module.iam.aws_iam_role_policy_attachment.execution`**                    | `aws_iam_role_policy_attachment`                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | `module.iam.aws_iam_role.execution`                                                                                                   |
| **`module.iam.aws_iam_role.task`**                                           | `aws_iam_role`                                       | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | None                                                                                                                                  |
| **`module.github_oidc.data.aws_caller_identity.current`**                    | `data.aws_caller_identity`                           | `FOUNDATION`            | $0.00                      | **KEEP** (Read-only)     | AWS STS                                                                                                                               |
| **`module.github_oidc.data.aws_partition.current`**                          | `data.aws_partition`                                 | `FOUNDATION`            | $0.00                      | **KEEP** (Read-only)     | AWS STS                                                                                                                               |
| **`module.github_oidc.aws_iam_openid_connect_provider.github`**              | `aws_iam_openid_connect_provider`                    | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | GitHub Actions OIDC Issuer                                                                                                            |
| **`module.github_oidc.aws_iam_role.github_actions`**                         | `aws_iam_role`                                       | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | `aws_iam_openid_connect_provider.github`                                                                                              |
| **`module.github_oidc.aws_iam_policy.github_deployment`**                    | `aws_iam_policy`                                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | None                                                                                                                                  |
| **`module.github_oidc.aws_iam_role_policy_attachment.github_deployment`**    | `aws_iam_role_policy_attachment`                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | `aws_iam_role.github_actions`, `github_deployment`                                                                                    |
| **`module.github_oidc.aws_iam_policy.terraform_state`**                      | `aws_iam_policy`                                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | S3 Bucket ARN                                                                                                                         |
| **`module.github_oidc.aws_iam_role_policy_attachment.terraform_state`**      | `aws_iam_role_policy_attachment`                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | `aws_iam_role.github_actions`, `terraform_state`                                                                                      |
| **`module.github_oidc.aws_iam_policy.terraform_alb`**                        | `aws_iam_policy`                                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | None                                                                                                                                  |
| **`module.github_oidc.aws_iam_role_policy_attachment.terraform_alb`**        | `aws_iam_role_policy_attachment`                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | `aws_iam_role.github_actions`, `terraform_alb`                                                                                        |
| **`module.github_oidc.aws_iam_policy.terraform_cloudwatch`**                 | `aws_iam_policy`                                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | None                                                                                                                                  |
| **`module.github_oidc.aws_iam_role_policy_attachment.terraform_cloudwatch`** | `aws_iam_role_policy_attachment`                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | `aws_iam_role.github_actions`, `terraform_cloudwatch`                                                                                 |
| **`module.github_oidc.aws_iam_policy.terraform_discovery`**                  | `aws_iam_policy`                                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | None                                                                                                                                  |
| **`module.github_oidc.aws_iam_role_policy_attachment.terraform_discovery`**  | `aws_iam_role_policy_attachment`                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | `aws_iam_role.github_actions`, `terraform_discovery`                                                                                  |
| **`module.github_oidc.aws_iam_policy.terraform_ecr`**                        | `aws_iam_policy`                                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | None                                                                                                                                  |
| **`module.github_oidc.aws_iam_role_policy_attachment.terraform_ecr`**        | `aws_iam_role_policy_attachment`                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | `aws_iam_role.github_actions`, `terraform_ecr`                                                                                        |
| **`module.github_oidc.aws_iam_policy.terraform_ecs`**                        | `aws_iam_policy`                                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | None                                                                                                                                  |
| **`module.github_oidc.aws_iam_role_policy_attachment.terraform_ecs`**        | `aws_iam_role_policy_attachment`                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | `aws_iam_role.github_actions`, `terraform_ecs`                                                                                        |
| **`module.github_oidc.aws_iam_policy.terraform_iam`**                        | `aws_iam_policy`                                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | Scoped to project prefix                                                                                                              |
| **`module.github_oidc.aws_iam_role_policy_attachment.terraform_iam`**        | `aws_iam_role_policy_attachment`                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | `aws_iam_role.github_actions`, `terraform_iam`                                                                                        |
| **`module.github_oidc.aws_iam_policy.terraform_network`**                    | `aws_iam_policy`                                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | None                                                                                                                                  |
| **`module.github_oidc.aws_iam_role_policy_attachment.terraform_network`**    | `aws_iam_role_policy_attachment`                     | `FOUNDATION`            | $0.00                      | **KEEP** (Survives Idle) | `aws_iam_role.github_actions`, `terraform_network`                                                                                    |
| **`module.vpc.data.aws_availability_zones.available`**                       | `data.aws_availability_zones`                        | `APPLICATION`           | $0.00                      | **RECREATED ON RESTORE** | AWS EC2 Region API                                                                                                                    |
| **`module.vpc.aws_vpc.main`**                                                | `aws_vpc`                                            | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | None                                                                                                                                  |
| **`module.vpc.aws_internet_gateway.main`**                                   | `aws_internet_gateway`                               | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `module.vpc.aws_vpc.main`                                                                                                             |
| **`module.vpc.aws_subnet.public[0]`**                                        | `aws_subnet`                                         | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `module.vpc.aws_vpc.main`                                                                                                             |
| **`module.vpc.aws_subnet.public[1]`**                                        | `aws_subnet`                                         | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `module.vpc.aws_vpc.main`                                                                                                             |
| **`module.vpc.aws_subnet.private[0]`**                                       | `aws_subnet`                                         | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `module.vpc.aws_vpc.main`                                                                                                             |
| **`module.vpc.aws_subnet.private[1]`**                                       | `aws_subnet`                                         | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `module.vpc.aws_vpc.main`                                                                                                             |
| **`module.vpc.aws_route_table.public`**                                      | `aws_route_table`                                    | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `aws_vpc.main`, `aws_internet_gateway.main`                                                                                           |
| **`module.vpc.aws_route_table_association.public[0]`**                       | `aws_route_table_association`                        | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `aws_subnet.public[0]`, `aws_route_table.public`                                                                                      |
| **`module.vpc.aws_route_table_association.public[1]`**                       | `aws_route_table_association`                        | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `aws_subnet.public[1]`, `aws_route_table.public`                                                                                      |
| **`module.vpc.aws_eip.nat`**                                                 | `aws_eip`                                            | `APPLICATION`           | $3.65 / mo (IPv4)          | **DESTROY** during Idle  | None                                                                                                                                  |
| **`module.vpc.aws_nat_gateway.main`**                                        | `aws_nat_gateway`                                    | `APPLICATION`           | ~$43.07 / mo               | **DESTROY** during Idle  | `aws_eip.nat`, `aws_subnet.public[0]`, `aws_internet_gateway.main`                                                                    |
| **`module.vpc.aws_route_table.private`**                                     | `aws_route_table`                                    | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `aws_vpc.main`, `aws_nat_gateway.main`                                                                                                |
| **`module.vpc.aws_route_table_association.private[0]`**                      | `aws_route_table_association`                        | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `aws_subnet.private[0]`, `aws_route_table.private`                                                                                    |
| **`module.vpc.aws_route_table_association.private[1]`**                      | `aws_route_table_association`                        | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `aws_subnet.private[1]`, `aws_route_table.private`                                                                                    |
| **`module.alb.aws_security_group.alb`**                                      | `aws_security_group`                                 | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `module.vpc.aws_vpc.main`                                                                                                             |
| **`module.alb.aws_lb.main`**                                                 | `aws_lb`                                             | `APPLICATION`           | ~$25.55 / mo (ALB+LCU)     | **DESTROY** during Idle  | `aws_security_group.alb`, `aws_subnet.public[*]`                                                                                      |
| **`module.alb.aws_lb_target_group.main`**                                    | `aws_lb_target_group`                                | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `module.vpc.aws_vpc.main`                                                                                                             |
| **`module.alb.aws_lb_listener.http`**                                        | `aws_lb_listener`                                    | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `aws_lb.main`, `aws_lb_target_group.main`                                                                                             |
| **`module.ecs.aws_ecs_cluster.main`**                                        | `aws_ecs_cluster`                                    | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | None                                                                                                                                  |
| **`module.ecs.aws_security_group.ecs`**                                      | `aws_security_group`                                 | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `module.vpc.aws_vpc.main`, `module.alb.aws_security_group.alb`                                                                        |
| **`module.ecs.aws_ecs_task_definition.main`**                                | `aws_ecs_task_definition`                            | `APPLICATION`           | $0.00                      | **DESTROY** during Idle  | `module.ecr`, `module.iam.execution`, `module.iam.task`, `module.ecs.aws_cloudwatch_log_group.ecs`                                    |
| **`module.ecs.aws_ecs_service.main`**                                        | `aws_ecs_service`                                    | `APPLICATION`           | ~$22.49 / mo (Fargate)     | **DESTROY** during Idle  | `aws_ecs_cluster.main`, `aws_ecs_task_definition.main`, `aws_lb_target_group.main`, `aws_subnet.private[*]`, `aws_security_group.ecs` |
| **`module.ecs.aws_cloudwatch_log_group.ecs`**                                | `aws_cloudwatch_log_group`                           | `CONDITIONAL RETENTION` | ~$0.10 / mo                | **DESTROY OR RETAIN**    | 30-day retention setting                                                                                                              |
| **`provider.tf` (Repository Root)**                                          | Standalone Provider File                             | `NEEDS REVIEW`          | $0.00                      | **CLEANUP** (Dead Code)  | References local profile `anna`                                                                                                       |

---

## 3. Exact Terraform State Addresses & State Sharing Analysis

### 3.1 State File Partitioning Today

- **State File 1 (`terraform/bootstrap/terraform.tfstate` - Local):**  
  Tracks the 4 S3 backend bucket resources. It is executed locally and disconnected from remote S3.
- **State File 2 (`finsight/production/terraform.tfstate` in S3 - Remote):**  
  Tracks **all 50 managed and data resources** in `terraform/root`.

### 3.2 Complete Address List in Remote State (`finsight/production/terraform.tfstate`)

```text
module.alb.aws_lb.main
module.alb.aws_lb_listener.http
module.alb.aws_lb_target_group.main
module.alb.aws_security_group.alb
module.ecr.aws_ecr_repository.this
module.ecs.aws_cloudwatch_log_group.ecs
module.ecs.aws_ecs_cluster.main
module.ecs.aws_ecs_service.main
module.ecs.aws_ecs_task_definition.main
module.ecs.aws_security_group.ecs
module.github_oidc.aws_iam_openid_connect_provider.github
module.github_oidc.aws_iam_policy.github_deployment
module.github_oidc.aws_iam_policy.terraform_alb
module.github_oidc.aws_iam_policy.terraform_cloudwatch
module.github_oidc.aws_iam_policy.terraform_discovery
module.github_oidc.aws_iam_policy.terraform_ecr
module.github_oidc.aws_iam_policy.terraform_ecs
module.github_oidc.aws_iam_policy.terraform_iam
module.github_oidc.aws_iam_policy.terraform_network
module.github_oidc.aws_iam_policy.terraform_state
module.github_oidc.aws_iam_role.github_actions
module.github_oidc.aws_iam_role_policy_attachment.github_deployment
module.github_oidc.aws_iam_role_policy_attachment.terraform_alb
module.github_oidc.aws_iam_role_policy_attachment.terraform_cloudwatch
module.github_oidc.aws_iam_role_policy_attachment.terraform_discovery
module.github_oidc.aws_iam_role_policy_attachment.terraform_ecr
module.github_oidc.aws_iam_role_policy_attachment.terraform_ecs
module.github_oidc.aws_iam_role_policy_attachment.terraform_iam
module.github_oidc.aws_iam_role_policy_attachment.terraform_network
module.github_oidc.aws_iam_role_policy_attachment.terraform_state
module.github_oidc.data.aws_caller_identity.current
module.github_oidc.data.aws_partition.current
module.iam.aws_iam_role.execution
module.iam.aws_iam_role.task
module.iam.aws_iam_role_policy_attachment.execution
module.vpc.aws_eip.nat
module.vpc.aws_internet_gateway.main
module.vpc.aws_nat_gateway.main
module.vpc.aws_route_table.private
module.vpc.aws_route_table.public
module.vpc.aws_route_table_association.private[0]
module.vpc.aws_route_table_association.private[1]
module.vpc.aws_route_table_association.public[0]
module.vpc.aws_route_table_association.public[1]
module.vpc.aws_subnet.private[0]
module.vpc.aws_subnet.private[1]
module.vpc.aws_subnet.public[0]
module.vpc.aws_subnet.public[1]
module.vpc.aws_vpc.main
module.vpc.data.aws_availability_zones.available
```

> [!CRITICAL]
> **Monolithic Colocation Hazard:** Notice that `module.github_oidc.*` and `module.ecr.*` reside in the **exact same state file** as `module.ecs.*`, `module.alb.*`, and `module.vpc.*`. Any blanket `terraform destroy` command run against this state destroys the OIDC role and ECR images alongside the ECS tasks.

---

## 4. Backend & State Storage Analysis

### 4.1 Production State Configuration (`terraform/root/main.tf`)

- **Backend Type:** `s3`
- **Bucket:** `finsight-finops-tfstate-locking-file`
- **Key:** `finsight/production/terraform.tfstate`
- **Region:** `sa-east-1`
- **Encryption:** Enforced (`encrypt = true`, server-side AES256)
- **State Locking:** **S3 Native Lockfile (`use_lockfile = true`)**
  - FinSight leverages Terraform 1.10+ native lockfile capabilities. When a run begins, Terraform acquires `finsight/production/terraform.tfstate.tflock` directly inside S3.
  - **DynamoDB table is NOT used** and is NOT required for state locking.
- **Versioning:** Enabled in S3 via `terraform/bootstrap/main.tf`.

### 4.2 Bootstrap State Configuration (`terraform/bootstrap/`)

- **Backend:** Default local backend (stores `terraform.tfstate` in `terraform/bootstrap/`).
- **Bucket Properties:**
  - `bucket = "finsight-finops-tfstate-locking-file"`
  - `lifecycle { prevent_destroy = true }`
  - `aws_s3_bucket_public_access_block` enforces `block_public_policy`, `block_public_acls`, `ignore_public_acls`, and `restrict_public_buckets`.

---

## 5. Dependency Analysis & Separation Breaking Points

Moving resources into separated states breaks direct in-memory Terraform HCL interpolations. Below is the exact cross-boundary dependency map and how each must be addressed.

```mermaid
graph TD
    subgraph "FOUNDATION TIER (Persistent)"
        ECR["module.ecr<br>(Repository URL & ARN)"]
        IAM["module.iam<br>(Execution & Task Role ARNs)"]
        OIDC["module.github_oidc<br>(GHA Role & OIDC Provider)"]
    end

    subgraph "APPLICATION TIER (Disposable)"
        VPC["module.vpc<br>(VPC ID, Subnets, NAT, EIP)"]
        ALB["module.alb<br>(ALB SG, Target Group ARN)"]
        ECS["module.ecs<br>(Cluster, Task Def, Service)"]
    end

    ECR -->|ecr_repository_url| ECS
    IAM -->|execution_role_arn, task_role_arn| ECS
    VPC -->|vpc_id, public_subnets| ALB
    VPC -->|vpc_id, private_subnets| ECS
    ALB -->|alb_sg_id, target_group_arn| ECS

    style ECR fill:#e1f5fe,stroke:#0288d1
    style IAM fill:#e1f5fe,stroke:#0288d1
    style OIDC fill:#e1f5fe,stroke:#0288d1
    style VPC fill:#fff3e0,stroke:#f57c00
    style ALB fill:#fff3e0,stroke:#f57c00
    style ECS fill:#ffebee,stroke:#d32f2f
```

### 5.1 Cross-Module References Crossing the Foundation/App Boundary

1. **ECR Image URL to ECS Task Definition:**  
   `module.ecs.ecr_repository_url = module.ecr.repository_url`  
   _Risk if split:_ In a separate state, `module.ecs` cannot read `module.ecr.repository_url` via HCL interpolation. It must consume it via `data.terraform_remote_state.foundation.outputs.ecr_repository_url` or a direct variable input.
2. **IAM Execution & Task Roles to ECS Task Definition:**  
   `module.ecs.execution_role_arn = module.iam.execution_role_arn`  
   `module.ecs.task_role_arn = module.iam.task_role_arn`  
   _Risk if split:_ Task definition creation fails if remote state outputs are missing.
3. **Synthetic / Ghost Dependency in `module.github_oidc`:**  
   Currently, `terraform/root/main.tf` passes:  
   `ecs_cluster_name = module.ecs.cluster_name`  
   `ecs_service_name = module.ecs.service_name`  
   to `module.github_oidc`.  
   _Audit Finding:_ Inspection of `terraform/modules/github-oidc/main.tf` reveals that `ecs_cluster_name` and `ecs_service_name` are placed into `locals` (lines 7–8) but **never referenced in any IAM policy statement**. The policies grant `Resource = "*"`. Passing them was creating a **false circular dependency** (Foundation depending on App). Removing these unused inputs allows Foundation to become completely self-contained.

---

## 6. Proposed Foundation vs. Application Division

```
┌─────────────────────────────────────────────────────────────────────────────┐
│ 1. BOOTSTRAP TIER (terraform/bootstrap)                                     │
│    • S3 State Bucket: finsight-finops-tfstate-locking-file                  │
│    • S3 Versioning, SSE Encryption, Public Access Block                     │
│    • Lifecycle: Created once locally. Never destroyed.                      │
├─────────────────────────────────────────────────────────────────────────────┤
│ 2. FOUNDATION TIER (terraform/foundation) — ZERO IDLE COST                  │
│    • GitHub OIDC Provider & GitHub Actions IAM Role (Authentication)        │
│    • GitHub Actions IAM Deployment & State Policies                         │
│    • Amazon ECR Repository (Container Registry)                             │
│    • ECS Task Execution Role & ECS Task Role (IAM Identities)               │
│    • Lifecycle: Long-lived. Never targeted by Idle Destroy.                 │
├─────────────────────────────────────────────────────────────────────────────┤
│ 3. APPLICATION TIER (terraform/app) — ~$94/MONTH IDLE COST                  │
│    • AWS VPC, Internet Gateway, Public Subnets, Private Subnets             │
│    • NAT Gateway & Elastic IP (~$46.72/mo)                                  │
│    • Application Load Balancer, Listener, Target Group, SG (~$25.55/mo)    │
│    • ECS Cluster, Task Definition, Fargate Service (~$22.49/mo)             │
│    • CloudWatch Log Group (/ecs/finsight-finops)                            │
│    • Lifecycle: Ephemeral. Safely destroyed on idle; restored on demand.   │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## 7. Proposed Target Folder Structure

The structure should adapt the existing codebase without duplicating modules:

```
terraform/
├── bootstrap/                          # [EXISTING] Unchanged
│   ├── main.tf
│   ├── variables.tf
│   ├── terraform.tfvars
│   └── terraform.tfstate
├── foundation/                         # [NEW DIRECTORY]
│   ├── backend.tf                      # key = "finsight/foundation/terraform.tfstate"
│   ├── main.tf                         # Calls ../modules/ecr, ../modules/iam, ../modules/github-oidc
│   ├── outputs.tf                      # Exports ecr_repository_url, execution_role_arn, task_role_arn
│   ├── terraform.tfvars                # region = "sa-east-1"
│   └── variables.tf                    # region, project_name, github_owner, github_repo, github_branch
├── app/                                # [REFACTORED ROOT]
│   ├── backend.tf                      # key = "finsight/app/terraform.tfstate"
│   ├── data.tf                         # data.terraform_remote_state.foundation
│   ├── main.tf                         # Calls ../modules/vpc, ../modules/alb, ../modules/ecs
│   ├── outputs.tf                      # Exports finsight_alb_url, vpc_id, cluster_name, service_name
│   ├── terraform.tfvars                # region = "sa-east-1", vpc_cidr = "10.20.0.0/16"
│   └── variables.tf                    # region, vpc_cidr, image_tag
└── modules/                            # [EXISTING] Modules remain shared and unmodified
    ├── alb/
    ├── ecr/
    ├── ecs/
    ├── github-oidc/
    ├── iam/
    └── vpc/
```

### Module and File Mapping

| Source File                            | Destination                    | Rationale                                                            |
| :------------------------------------- | :----------------------------- | :------------------------------------------------------------------- |
| `terraform/root/main.tf` (lines 26–29) | `terraform/foundation/main.tf` | Moves `module.ecr` into Foundation                                   |
| `terraform/root/main.tf` (lines 35–38) | `terraform/foundation/main.tf` | Moves `module.iam` into Foundation                                   |
| `terraform/root/main.tf` (lines 61–73) | `terraform/foundation/main.tf` | Moves `module.github_oidc` into Foundation (omits unused ECS inputs) |
| `terraform/root/main.tf` (lines 30–34) | `terraform/app/main.tf`        | Keeps `module.vpc` in Application                                    |
| `terraform/root/main.tf` (lines 39–54) | `terraform/app/main.tf`        | Keeps `module.ecs` in Application                                    |
| `terraform/root/main.tf` (lines 55–60) | `terraform/app/main.tf`        | Keeps `module.alb` in Application                                    |
| `terraform/provider.tf` (root)         | DELETE / ARCHIVE               | Unused dead code referencing personal profile `anna`                 |

---

## 8. Proposed State Keys

All state files share the single secured S3 bucket created in bootstrap (`finsight-finops-tfstate-locking-file`), strictly segregated by key prefix:

```
s3://finsight-finops-tfstate-locking-file/
├── finsight/
│   ├── foundation/
│   │   ├── terraform.tfstate          # [NEW] Persistent core (OIDC, ECR, IAM)
│   │   └── terraform.tfstate.tflock   # S3 native lock
│   ├── app/
│   │   ├── terraform.tfstate          # [NEW] Disposable application (VPC, ALB, ECS)
│   │   └── terraform.tfstate.tflock   # S3 native lock
│   └── production/
│       └── terraform.tfstate          # [LEGACY] Preserved as pre-migration baseline
└── backups/
    └── pre_migration_backup_*.tfstate # Disaster recovery snapshot
```

---

## 9. Safe Migration Sequence (Zero Downtime, Non-Destructive)

To separate state without deleting or recreating live AWS infrastructure, execute the following phased migration.

### Step 9.1: Remote State Backup

Before any command, pull and snapshot the remote monolithic state:

```bash
cd terraform/root
terraform state pull > ../../state_backup_monolith_$(date +%Y%m%d_%H%M%S).json
# Copy to S3 backup vault
aws s3 cp ../../state_backup_monolith_*.json s3://finsight-finops-tfstate-locking-file/backups/
```

### Step 9.2: Create Foundation Layer & Migrate State Addresses

1. Author `terraform/foundation/main.tf`, `variables.tf`, `outputs.tf`, and `backend.tf`.
2. Initialize Foundation backend:
   ```bash
   cd terraform/foundation
   terraform init
   ```
3. Move Foundation resources directly from monolithic state to Foundation state using `terraform state mv` with state cross-referencing:

   ```bash
   # Move ECR
   terraform state mv \
     -state=../../state_backup_monolith.json \
     -state-out=terraform.tfstate \
     module.ecr module.ecr

   # Move IAM Roles
   terraform state mv \
     -state=../../state_backup_monolith.json \
     -state-out=terraform.tfstate \
     module.iam module.iam

   # Move GitHub OIDC
   terraform state mv \
     -state=../../state_backup_monolith.json \
     -state-out=terraform.tfstate \
     module.github_oidc module.github_oidc
   ```

4. Push newly populated state to remote S3:
   ```bash
   terraform state push terraform.tfstate
   ```
5. Run Plan Verification in Foundation:
   ```bash
   terraform plan
   ```
   **Checkpoint:** Must return `No changes. Your infrastructure matches the configuration.`

### Step 9.3: Migrate Application Layer

1. Author `terraform/app/main.tf`, `data.tf` (reading Foundation outputs), `variables.tf`, `outputs.tf`, and `backend.tf`.
2. Initialize App backend:
   ```bash
   cd terraform/app
   terraform init
   ```
3. Move Application resources from the remaining backup state into App state:
   ```bash
   terraform state mv -state=../../state_backup_monolith.json -state-out=terraform.tfstate module.vpc module.vpc
   terraform state mv -state=../../state_backup_monolith.json -state-out=terraform.tfstate module.alb module.alb
   terraform state mv -state=../../state_backup_monolith.json -state-out=terraform.tfstate module.ecs module.ecs
   ```
4. Push populated state to remote App state key:
   ```bash
   terraform state push terraform.tfstate
   ```
5. Run Plan Verification in App:
   ```bash
   terraform plan -var="image_tag=v1"
   ```
   **Checkpoint:** Must return `No changes. Your infrastructure matches the configuration.`

---

## 10. Rollback Procedure

If any issue, drift, or state lock error occurs during migration:

1. **Immediate Abort:** Do not apply any destructive plans.
2. **Restore Monolithic State:**
   ```bash
   cd terraform/root
   terraform state push ../../state_backup_monolith_<timestamp>.json
   ```
3. **Verify Monolithic Integrity:**
   ```bash
   terraform plan -var="image_tag=v1"
   ```
4. **Purge Test S3 Keys:**
   ```bash
   aws s3 rm s3://finsight-finops-tfstate-locking-file/finsight/foundation/ --recursive
   aws s3 rm s3://finsight-finops-tfstate-locking-file/finsight/app/ --recursive
   ```
5. Since no cloud resources were mutated, the system returns immediately to 100% operational baseline.

---

## 11. Risks and Mitigations

| Risk                                  | Severity     | Root Cause                                        | Prevention & Mitigation                                                                                                                                     |
| :------------------------------------ | :----------- | :------------------------------------------------ | :---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **OIDC Role Accidental Deletion**     | **CRITICAL** | Running destroy against monolithic root           | Physically moving `module.github_oidc` to `terraform/foundation`. The destroy workflow will point exclusively to `terraform/app` and cannot see Foundation. |
| **ECR Image Deletion**                | **HIGH**     | ECR repository deleted on destroy                 | Moving `module.ecr` to Foundation ensures existing Docker images are permanently retained across idle cycles.                                               |
| **Unattached EIP Cost Leak**          | **MEDIUM**   | NAT deleted while EIP is retained                 | Keeping `aws_eip.nat` inside `module.vpc` in Application ensures the EIP is released simultaneously when the VPC is destroyed.                              |
| **Broken Remote State Output**        | **MEDIUM**   | App refers to Foundation output that changes name | Strictly naming outputs in Foundation (`ecr_repository_url`, `execution_role_arn`, `task_role_arn`) and asserting plan validation before merging.           |
| **Lock Contention on S3 Native Lock** | **LOW**      | Simultaneous workflows running                    | Both workflows set `concurrency: group: finsight-lifecycle-lock, cancel-in-progress: false`.                                                                |

---

## 12. Idle and Restore Readiness Assessment

Following the proposed state separation:

- **Can Idle Pipeline target Application state only?**  
  **YES.** Running `terraform destroy` in `terraform/app` deletes ECS, ALB, and VPC/NAT Gateway, instantly eliminating ~$94/month in cloud spend.
- **Can Restore Pipeline target Application state only?**  
  **YES.** Running `terraform apply` in `terraform/app` provisions fresh networking, ALB, and ECS service in ~3–4 minutes.
- **Does Foundation remain untouched?**  
  **YES.** Foundation state (`finsight/foundation/terraform.tfstate`) is in a separate directory and is never referenced by destroy commands.
- **Does GitHub OIDC continue working?**  
  **YES.** The OIDC Provider and IAM role remain perpetually active in AWS IAM.
- **Do ECR Images remain available?**  
  **YES.** Stored images in `finsight-finops` remain untouched in ECR, allowing ECS to pull the latest image immediately upon restore without requiring a Docker rebuild.
- **Does existing Deployment workflow continue working?**  
  **YES.** The existing `.github/workflows/deploy.yml` simply updates `TF_DIR: terraform/app`.

---

## 13. Exact Next Implementation Steps

The lifecycle implementation proceeds in structured phases:

1. **Phase 1B (Foundation State Creation):**  
   Create `terraform/foundation/`, extract `module.ecr`, `module.iam`, and `module.github_oidc`, and migrate their state without cloud downtime.
2. **Phase 1C (Application State Refactoring):**  
   Create `terraform/app/`, configure `data.terraform_remote_state.foundation`, migrate remaining networking/compute state, and verify `terraform plan` is completely clean.
3. **Phase 2 (Lifecycle Automation):**  
   Implement `.github/workflows/terraform-idle.yml` and `.github/workflows/terraform-restore.yml` with manual dispatch approvals, account validation, and post-destruction checks.
4. **Phase 3 (Validation Drill):**  
   Execute a test idle cycle during scheduled maintenance to verify full teardown, zero residual billing, and seamless Streamlit application restoration.

---

_Report compiled autonomously via read-only inspection of FinSight FinOps repository._  
_Timestamp: November 30, 2026_

testing restore and every flow
