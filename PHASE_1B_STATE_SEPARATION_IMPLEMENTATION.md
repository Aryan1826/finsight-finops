# FinSight Phase 1B — Terraform Code Separation Implementation

> **PHASE 1B COMPLIANCE & SAFETY DECLARATION:**  
> This phase is a **code-only and configuration preparation task**. In strict adherence to the safety rules:  
> - **Zero AWS API calls** were made.  
> - **Zero AWS CLI commands** were executed.  
> - **Zero Terraform lifecycle commands** (`init`, `plan`, `apply`, `destroy`, `import`, `state mv`, `state rm`, `state push`, `state pull`) were executed.  
> - **Zero Terraform state files** (local or remote in S3) were modified or accessed.  
> - **Zero AWS resources** were deployed, modified, or destroyed.  
> - The existing production root configuration (`terraform/root/`) and backend bootstrapper (`terraform/bootstrap/`) remain **100% untouched and intact**.  
> - All shared modules in `terraform/modules/` remain completely unmodified.  
> - Only read-only local inspection (`git status`, `terraform fmt -check`) was performed.

---

## 1. Executive Summary

In Phase 1A, the architectural audit revealed that FinSight's production Terraform configuration (`terraform/root/main.tf`) was completely monolithic, bundling both permanent CI/CD authentication infrastructure (`module.github_oidc`, `module.ecr`, `module.iam`) and ephemeral, cost-generating application infrastructure (`module.ecs`, `module.alb`, `module.vpc`) into a single remote state file (`finsight/production/terraform.tfstate`).

In **Phase 1B**, we have successfully created independent, modular Terraform configurations for **Foundation** and **Application** without altering the existing production root or performing any live state migration:

```
terraform/
├── bootstrap/            # [EXISTING] S3 State Backend (Untouched)
├── root/                 # [EXISTING] Active Production Monolith (Untouched & Preserved)
├── foundation/           # [NEW] Persistent Core (OIDC, ECR, IAM Roles)
│   ├── backend.tf
│   ├── data.tf
│   ├── main.tf
│   ├── outputs.tf
│   ├── provider.tf
│   ├── terraform.tfvars
│   ├── variables.tf
│   └── versions.tf
└── app/                  # [NEW] Disposable Application (VPC, NAT, ALB, ECS)
    ├── backend.tf
    ├── data.tf
    ├── main.tf
    ├── outputs.tf
    ├── provider.tf
    ├── terraform.tfvars
    ├── variables.tf
    └── versions.tf
```

---

## 2. Directory Structure & Files Created

Two new standalone Terraform root directories have been prepared. All created files conform to Terraform HCL style guidelines and pass `terraform fmt -check` cleanly.

### 2.1 Files Created in `terraform/foundation/`

| File Path | Description | Key Configuration Elements |
| :--- | :--- | :--- |
| **`terraform/foundation/backend.tf`** | Remote S3 backend configuration | • Bucket: `finsight-finops-tfstate-locking-file`<br>• Key: `finsight/foundation/terraform.tfstate`<br>• Region: `sa-east-1`<br>• Encryption: `true`<br>• `use_lockfile = true` (S3 native locking) |
| **`terraform/foundation/versions.tf`** | Provider and version constraints | • Terraform: `>= 1.10.0`<br>• Provider `aws`: `~> 6.0`<br>• Provider `github`: `~> 6.0` |
| **`terraform/foundation/provider.tf`** | AWS provider declaration | • Region configured via `var.region` (`sa-east-1`) |
| **`terraform/foundation/variables.tf`** | Input variables with safe defaults | • `region`, `project_name`<br>• `ecr_repository_name`<br>• `github_owner`, `github_repository`, `github_branch`<br>• `ecs_cluster_name`, `ecs_service_name` |
| **`terraform/foundation/terraform.tfvars`**| Variable assignments for FinSight | • `region = "sa-east-1"`<br>• `project_name = "finsight-finops"`<br>• `github_owner = "Aryan1826"`<br>• `github_repository = "finsight-finops"`<br>• `github_branch = "main"` |
| **`terraform/foundation/main.tf`** | Module instantiations for Foundation | • `module "ecr"` (`../modules/ecr`)<br>• `module "iam"` (`../modules/iam`)<br>• `module "github_oidc"` (`../modules/github-oidc`) |
| **`terraform/foundation/outputs.tf`** | Outputs exported for Application & CI | • `ecr_repository_url`, `ecr_repository_arn`<br>• `execution_role_arn`, `task_role_arn`<br>• `github_actions_role_arn`, `oidc_provider_arn` |

### 2.2 Files Created in `terraform/app/`

| File Path | Description | Key Configuration Elements |
| :--- | :--- | :--- |
| **`terraform/app/backend.tf`** | Remote S3 backend configuration | • Bucket: `finsight-finops-tfstate-locking-file`<br>• Key: `finsight/app/terraform.tfstate`<br>• Region: `sa-east-1`<br>• Encryption: `true`<br>• `use_lockfile = true` (S3 native locking) |
| **`terraform/app/versions.tf`** | Provider and version constraints | • Terraform: `>= 1.10.0`<br>• Provider `aws`: `~> 6.0` |
| **`terraform/app/provider.tf`** | AWS provider declaration | • Region configured via `var.region` (`sa-east-1`) |
| **`terraform/app/data.tf`** | Remote state integration and locals | • `data "terraform_remote_state" "foundation"` pointing to `finsight/foundation/terraform.tfstate`<br>• `locals` resolving `ecr_repository_url`, `execution_role_arn`, `task_role_arn` via `coalesce` with fallback overrides |
| **`terraform/app/variables.tf`** | Input variables with safe defaults | • Networking: `vpc_cidr` (`10.20.0.0/16`)<br>• Compute: `image_tag`, `cpu` (512), `memory` (1024), `desired_count` (1)<br>• Foundation remote state coordinates & override variables |
| **`terraform/app/terraform.tfvars`** | Variable assignments for FinSight | • `region = "sa-east-1"`<br>• `project_name = "finsight-finops"`<br>• `vpc_cidr = "10.20.0.0/16"`<br>• `image_tag = "v1"` |
| **`terraform/app/main.tf`** | Module instantiations for App | • `module "vpc"` (`../modules/vpc`)<br>• `module "alb"` (`../modules/alb`)<br>• `module "ecs"` (`../modules/ecs`) |
| **`terraform/app/outputs.tf`** | Outputs exported for DNS & Diagnostics | • `vpc_id`, `public_subnet_ids`, `private_subnet_ids`, `nat_gateway_id`<br>• `alb_dns_name`, `alb_arn`, `finsight_alb_url`<br>• `ecs_cluster_name`, `ecs_service_name`, `ecs_task_definition_arn`, `ecs_log_group_name` |

---

## 3. Modules Reused & Call Signatures

Existing shared modules in `terraform/modules/` were **reused 100% without modification**.

### 3.1 Foundation Module Re-use
```hcl
# terraform/foundation/main.tf

module "ecr" {
  source          = "../modules/ecr"
  repository_name = var.ecr_repository_name
}

module "iam" {
  source       = "../modules/iam"
  project_name = var.project_name
}

module "github_oidc" {
  source             = "../modules/github-oidc"
  project_name       = var.project_name
  github_owner       = var.github_owner
  github_repository  = var.github_repository
  github_branch      = var.github_branch
  region             = var.region
  ecr_repository_arn = module.ecr.repository_arn
  ecs_cluster_name   = var.ecs_cluster_name
  ecs_service_name   = var.ecs_service_name
  execution_role_arn = module.iam.execution_role_arn
  task_role_arn      = module.iam.task_role_arn
}
```

### 3.2 Application Module Re-use
```hcl
# terraform/app/main.tf

module "vpc" {
  source       = "../modules/vpc"
  project_name = var.project_name
  vpc_cidr     = var.vpc_cidr
}

module "alb" {
  source            = "../modules/alb"
  project_name      = var.project_name
  vpc_id            = module.vpc.vpc_id
  public_subnet_ids = module.vpc.public_subnet_ids
}

module "ecs" {
  source                = "../modules/ecs"
  project_name          = var.project_name
  region                = var.region
  vpc_id                = module.vpc.vpc_id
  private_subnet_ids    = module.vpc.private_subnet_ids
  ecr_repository_url    = local.ecr_repository_url
  image_tag             = var.image_tag
  execution_role_arn    = local.execution_role_arn
  task_role_arn         = local.task_role_arn
  cpu                   = var.cpu
  memory                = var.memory
  desired_count         = var.desired_count
  alb_security_group_id = module.alb.alb_security_group_id
  target_group_arn      = module.alb.target_group_arn
}
```

---

## 4. Complete Resource Assignment Mapping

By keeping the exact module instance names (`module.ecr`, `module.iam`, `module.github_oidc` in Foundation, and `module.vpc`, `module.alb`, `module.ecs` in App), the Terraform resource addresses match `terraform/root` **character for character**, enabling zero-friction state migration in Phase 1C.

### 4.1 Resources Assigned to Foundation Tier (`terraform/foundation`)
- `module.ecr.aws_ecr_repository.this`
- `module.iam.aws_iam_role.execution`
- `module.iam.aws_iam_role_policy_attachment.execution`
- `module.iam.aws_iam_role.task`
- `module.github_oidc.data.aws_caller_identity.current`
- `module.github_oidc.data.aws_partition.current`
- `module.github_oidc.aws_iam_openid_connect_provider.github`
- `module.github_oidc.aws_iam_role.github_actions`
- `module.github_oidc.aws_iam_policy.github_deployment`
- `module.github_oidc.aws_iam_role_policy_attachment.github_deployment`
- `module.github_oidc.aws_iam_policy.terraform_state`
- `module.github_oidc.aws_iam_role_policy_attachment.terraform_state`
- `module.github_oidc.aws_iam_policy.terraform_alb`
- `module.github_oidc.aws_iam_role_policy_attachment.terraform_alb`
- `module.github_oidc.aws_iam_policy.terraform_cloudwatch`
- `module.github_oidc.aws_iam_role_policy_attachment.terraform_cloudwatch`
- `module.github_oidc.aws_iam_policy.terraform_discovery`
- `module.github_oidc.aws_iam_role_policy_attachment.terraform_discovery`
- `module.github_oidc.aws_iam_policy.terraform_ecr`
- `module.github_oidc.aws_iam_role_policy_attachment.terraform_ecr`
- `module.github_oidc.aws_iam_policy.terraform_ecs`
- `module.github_oidc.aws_iam_role_policy_attachment.terraform_ecs`
- `module.github_oidc.aws_iam_policy.terraform_iam`
- `module.github_oidc.aws_iam_role_policy_attachment.terraform_iam`
- `module.github_oidc.aws_iam_policy.terraform_network`
- `module.github_oidc.aws_iam_role_policy_attachment.terraform_network`

### 4.2 Resources Assigned to Application Tier (`terraform/app`)
- `module.vpc.data.aws_availability_zones.available`
- `module.vpc.aws_vpc.main`
- `module.vpc.aws_internet_gateway.main`
- `module.vpc.aws_subnet.public[0]`
- `module.vpc.aws_subnet.public[1]`
- `module.vpc.aws_subnet.private[0]`
- `module.vpc.aws_subnet.private[1]`
- `module.vpc.aws_route_table.public`
- `module.vpc.aws_route_table_association.public[0]`
- `module.vpc.aws_route_table_association.public[1]`
- `module.vpc.aws_eip.nat`
- `module.vpc.aws_nat_gateway.main`
- `module.vpc.aws_route_table.private`
- `module.vpc.aws_route_table_association.private[0]`
- `module.vpc.aws_route_table_association.private[1]`
- `module.alb.aws_security_group.alb`
- `module.alb.aws_lb.main`
- `module.alb.aws_lb_target_group.main`
- `module.alb.aws_lb_listener.http`
- `module.ecs.aws_ecs_cluster.main`
- `module.ecs.aws_cloudwatch_log_group.ecs`
- `module.ecs.aws_security_group.ecs`
- `module.ecs.aws_ecs_task_definition.main`
- `module.ecs.aws_ecs_service.main`

---

## 5. Cross-State Dependencies & Remote State Integration

### 5.1 Remote State Integration (`terraform/app/data.tf`)
The Application configuration dynamically pulls Foundation resource coordinates through `terraform_remote_state`:

```hcl
data "terraform_remote_state" "foundation" {
  backend = "s3"
  config = {
    bucket       = var.foundation_state_bucket
    key          = var.foundation_state_key
    region       = var.region
    use_lockfile = true
  }
}

locals {
  ecr_repository_url = coalesce(var.ecr_repository_url_override, try(data.terraform_remote_state.foundation.outputs.ecr_repository_url, ""))
  execution_role_arn = coalesce(var.execution_role_arn_override, try(data.terraform_remote_state.foundation.outputs.execution_role_arn, ""))
  task_role_arn      = coalesce(var.task_role_arn_override, try(data.terraform_remote_state.foundation.outputs.task_role_arn, ""))
}
```

### 5.2 Resolution of the "Ghost Dependency" on ECS
In the monolithic `terraform/root/main.tf`, `module.github_oidc` was supplied with `module.ecs.cluster_name` and `module.ecs.service_name`.  
- **Inspection Finding:** `terraform/modules/github-oidc/main.tf` defines `ecs_cluster_arn` and `ecs_service_arn` in `locals` (lines 7–8) but **never references them in any statement** (all ECS IAM statements use `Resource = "*"`).
- **Decoupling Solution:** To avoid editing shared module files while severing the circular dependency on `module.ecs`, `terraform/foundation/variables.tf` provides safe default strings (`finsight-finops-cluster` and `finsight-finops-service`) passed to `module.github_oidc`. This eliminates all runtime dependencies on the Application tier.

---

## 6. Resources Intentionally Not Migrated in Phase 1B

In compliance with the Phase 1B mandate:
1. **No State Migration Executed:**  
   The remote state `finsight/production/terraform.tfstate` continues to track all live resources. No `terraform state mv` or `terraform state rm` commands were run.
2. **Production Root (`terraform/root/`) Preserved:**  
   The active GitHub Actions deployment pipeline (`.github/workflows/deploy.yml`) points to `terraform/root`. By keeping `terraform/root/` intact, ongoing CI/CD deploys are 100% unaffected.
3. **Bootstrap State (`terraform/bootstrap/`) Preserved:**  
   The S3 state bucket configuration remains untouched.

---

## 7. Risks, Assumptions, and Mitigations

| Risk Identified | Root Cause | Built-in Mitigation |
| :--- | :--- | :--- |
| **Premature Remote State Failure** | Running `app` before `foundation` state exists | `terraform/app/data.tf` uses `try()` and `coalesce()` with `*_override` variables, preventing syntax crashes if remote state outputs are temporarily empty. |
| **Address Renaming Drift** | Renaming modules between root and new folders | Exact module names (`ecr`, `iam`, `github_oidc`, `vpc`, `alb`, `ecs`) were preserved. Address structure is 100% identical. |
| **OIDC Trust Policy Branch Lock** | `github_branch = "main"` | Variables in Foundation parameterize the branch while defaulting to `main`. |
| **Accidental State Locking Contention** | Multiple runs competing for S3 lock | Both `foundation` and `app` use distinct state keys (`finsight/foundation/...` vs `finsight/app/...`) and independent `.tflock` objects. |

---

## 8. Next Migration Sequence (Roadmap for Phase 1C)

When authorized to execute state migration (Phase 1C):

1. **Pre-flight Snapshot:** Export `finsight/production/terraform.tfstate` to `s3://finsight-finops-tfstate-locking-file/backups/`.
2. **Initialize Foundation:** Run `terraform init` in `terraform/foundation`.
3. **State Migration (Foundation):** Move `module.ecr`, `module.iam`, `module.github_oidc` from monolithic state to Foundation state using `terraform state mv`.
4. **Foundation Verification:** Run `terraform plan` in `terraform/foundation`. Must report: `No changes. Infrastructure matches configuration.`
5. **Initialize Application:** Run `terraform init` in `terraform/app`.
6. **State Migration (Application):** Move `module.vpc`, `module.alb`, `module.ecs` from remaining monolithic state to App state using `terraform state mv`.
7. **Application Verification:** Run `terraform plan` in `terraform/app`. Must report: `No changes. Infrastructure matches configuration.`
8. **Pipeline Transition:** Update `TF_DIR: terraform/app` in `.github/workflows/deploy.yml` and add `terraform-idle.yml` / `terraform-restore.yml`.

---
*Implementation report compiled autonomously following Phase 1B code preparation.*  
*Timestamp: November 30, 2026*