# FinSight Lifecycle Automation — Phase 1E: State Migration Blueprint

**Project:** FinSight – Cloud Cost Optimization & Governance (FinOps) Tool  
**Repository Path:** `d:\work\aryan-rangani\Deployment\finsight-finops`  
**Phase:** 1E — State Migration Blueprint (Planning & Architectural Design Only)  
**Date:** November 2026  
**Status:** Completed  

---

## 1. Executive Summary

This blueprint defines the production-grade, non-destructive migration procedure to decouple the monolithic Terraform state (`finsight/production/terraform.tfstate`) into two independent, purpose-built state files:
1. **Foundation State (`finsight/foundation/terraform.tfstate`):** Owns 22 long-lived, zero-idle-cost infrastructure resources (Amazon ECR, GitHub Actions OIDC provider, ECS IAM execution and task roles, deployment IAM policies).
2. **Application State (`finsight/app/terraform.tfstate`):** Owns 23 disposable, cost-generating infrastructure resources (VPC, Subnets, NAT Gateway, Elastic IP, ALB, Target Groups, ECS Cluster, Task Definition, Service, and CloudWatch Log Group).

The Bootstrap backend infrastructure (`finsight-finops-tfstate-locking-file` S3 bucket in `sa-east-1`) remains completely decoupled, independent, and untouched.

### Strict Safety Compliance Confirmation
- **AWS API / CLI Calls:** 0 (Zero)
- **Terraform Operations Run:** 0 (Zero `init`, `plan`, `apply`, `destroy`, `import`, or `state` operations)
- **Live State Access / Mutations:** 0 (Zero access, reads, modifications, or transfers)
- **Live Infrastructure Impacts:** 0 (Zero resources created, modified, or destroyed)
- **Existing Production Workflows:** 100% untouched (`terraform/root/` and `.github/workflows/deploy.yml` remain active)

---

## 2. Phase 1D Verification & State Dependency Analysis

### 2.1 Application Remote-State Logic Inspection
Source code inspection of [terraform/app/data.tf](file:///d:/work/aryan-rangani/Deployment/finsight-finops/terraform/app/data.tf) and [terraform/app/variables.tf](file:///d:/work/aryan-rangani/Deployment/finsight-finops/terraform/app/variables.tf) confirms the Phase 1D fixes:

- **Foundation Output Resolution:**
  Foundation outputs are retrieved via `data.terraform_remote_state.foundation.outputs.*` using `try(..., null)`.
- **Null and Empty-String Handling:**
  Ternary resolution ensures that neither `null` nor `""` can crash Terraform evaluation:
  ```hcl
  ecr_repository_url = (
    local.foundation_ecr_repository_url != null && local.foundation_ecr_repository_url != ""
    ? local.foundation_ecr_repository_url
    : (var.ecr_repository_url_override != null && var.ecr_repository_url_override != "" ? var.ecr_repository_url_override : null)
  )
  ```
  `coalesce()` has been completely removed.
- **Override Variable Validation:**
  The variables `ecr_repository_url_override`, `execution_role_arn_override`, and `task_role_arn_override` in `terraform/app/variables.tf` include regex validation blocks. They permit `null` by default but reject empty strings or malformed ARNs/URLs.
- **Check Blocks Warning-Only Behavior:**
  In Terraform 1.5+, `check` blocks with `assert` conditions emit **warnings only**; they do not halt `plan` or `apply`. However, in [terraform/modules/ecs/variables.tf](file:///d:/work/aryan-rangani/Deployment/finsight-finops/terraform/modules/ecs/variables.tf), `ecr_repository_url`, `execution_role_arn`, and `task_role_arn` have `type = string` with no default. If they resolve to `null`, Terraform's core argument validator halts plan execution immediately with a type mismatch error.
- **Absent State File S3 Dependency:**
  `data.terraform_remote_state` executes during Terraform's initial state refresh phase. If the key `finsight/foundation/terraform.tfstate` is absent from S3, Terraform aborts with `NoSuchKey` before evaluating `locals` or `check` blocks. `try()` **cannot** catch backend refresh failures. Consequently, Application state cannot be planned until Foundation state exists in S3.

### 2.2 GitHub OIDC IAM Permissions Inspection
Source code inspection of [terraform/modules/github-oidc/state-policy.tf](file:///d:/work/aryan-rangani/Deployment/finsight-finops/terraform/modules/github-oidc/state-policy.tf) and [terraform/modules/github-oidc/main.tf](file:///d:/work/aryan-rangani/Deployment/finsight-finops/terraform/modules/github-oidc/main.tf) confirms:

- **Exact S3 Resource ARNs:**
  Both policies explicitly grant access to:
  - `arn:aws:s3:::finsight-finops-tfstate-locking-file/finsight/production/terraform.tfstate`
  - `arn:aws:s3:::finsight-finops-tfstate-locking-file/finsight/foundation/terraform.tfstate`
  - `arn:aws:s3:::finsight-finops-tfstate-locking-file/finsight/app/terraform.tfstate`
  - Plus their respective `.tflock` objects.
- **Bucket-Level Listing:**
  `s3:ListBucket` is granted strictly on `arn:aws:s3:::finsight-finops-tfstate-locking-file` with `s3:prefix` conditions matching `finsight/production/terraform.tfstate*`, `finsight/foundation/terraform.tfstate*`, and `finsight/app/terraform.tfstate*`.
- **Lockfile Scoping:**
  `s3:GetObject`, `s3:PutObject`, and `s3:DeleteObject` are permitted on `.tflock` objects, which is required to acquire and release S3 native locks.
- **Policy Comparison Finding:**
  In `state-policy.tf`, `DeleteObject` is restricted strictly to `.tflock` objects, while in `main.tf` (`aws_iam_policy.github_deployment`), `DeleteObject` is permitted on both `.tfstate` and `.tflock` objects. Because both policies attach to `aws_iam_role.github_actions`, the role effectively has delete permissions on state files. This is functional for state migration but should be refined for the Idle pipeline.

---

## 3. Full Resource Migration Matrix

Every resource currently managed under the monolithic `terraform/root/` configuration (45 total resource instances across 6 modules) is mapped below with source address, target tier, target address, migration method, dependencies, and risk level.

| # | Current Resource Address (`root`) | Target State | Target Address (`foundation` or `app`) | Migration Method | Dependencies | Risk |
|---|---|---|---|---|---|---|
| **1** | `module.ecr.aws_ecr_repository.this` | Foundation | `module.ecr.aws_ecr_repository.this` | `terraform state mv` | None | Low (Protected) |
| **2** | `module.iam.aws_iam_role.execution` | Foundation | `module.iam.aws_iam_role.execution` | `terraform state mv` | None | Low (Protected) |
| **3** | `module.iam.aws_iam_role_policy_attachment.execution` | Foundation | `module.iam.aws_iam_role_policy_attachment.execution` | `terraform state mv` | `module.iam.aws_iam_role.execution` | Low (Protected) |
| **4** | `module.iam.aws_iam_role.task` | Foundation | `module.iam.aws_iam_role.task` | `terraform state mv` | None | Low (Protected) |
| **5** | `module.github_oidc.aws_iam_openid_connect_provider.github` | Foundation | `module.github_oidc.aws_iam_openid_connect_provider.github` | `terraform state mv` | None | Low (Protected) |
| **6** | `module.github_oidc.aws_iam_role.github_actions` | Foundation | `module.github_oidc.aws_iam_role.github_actions` | `terraform state mv` | `aws_iam_openid_connect_provider.github` | Low (Protected) |
| **7** | `module.github_oidc.aws_iam_policy.github_deployment` | Foundation | `module.github_oidc.aws_iam_policy.github_deployment` | `terraform state mv` | `module.ecr`, `module.iam` | Low (Protected) |
| **8** | `module.github_oidc.aws_iam_role_policy_attachment.github_deployment` | Foundation | `module.github_oidc.aws_iam_role_policy_attachment.github_deployment` | `terraform state mv` | `github_actions`, `github_deployment` | Low (Protected) |
| **9** | `module.github_oidc.aws_iam_policy.terraform_state` | Foundation | `module.github_oidc.aws_iam_policy.terraform_state` | `terraform state mv` | None | Low (Protected) |
| **10** | `module.github_oidc.aws_iam_role_policy_attachment.terraform_state` | Foundation | `module.github_oidc.aws_iam_role_policy_attachment.terraform_state` | `terraform state mv` | `github_actions`, `terraform_state` | Low (Protected) |
| **11** | `module.github_oidc.aws_iam_policy.terraform_alb` | Foundation | `module.github_oidc.aws_iam_policy.terraform_alb` | `terraform state mv` | None | Low (Protected) |
| **12** | `module.github_oidc.aws_iam_role_policy_attachment.terraform_alb` | Foundation | `module.github_oidc.aws_iam_role_policy_attachment.terraform_alb` | `terraform state mv` | `github_actions`, `terraform_alb` | Low (Protected) |
| **13** | `module.github_oidc.aws_iam_policy.terraform_cloudwatch` | Foundation | `module.github_oidc.aws_iam_policy.terraform_cloudwatch` | `terraform state mv` | None | Low (Protected) |
| **14** | `module.github_oidc.aws_iam_role_policy_attachment.terraform_cloudwatch` | Foundation | `module.github_oidc.aws_iam_role_policy_attachment.terraform_cloudwatch` | `terraform state mv` | `github_actions`, `terraform_cloudwatch` | Low (Protected) |
| **15** | `module.github_oidc.aws_iam_policy.terraform_discovery` | Foundation | `module.github_oidc.aws_iam_policy.terraform_discovery` | `terraform state mv` | None | Low (Protected) |
| **16** | `module.github_oidc.aws_iam_role_policy_attachment.terraform_discovery` | Foundation | `module.github_oidc.aws_iam_role_policy_attachment.terraform_discovery` | `terraform state mv` | `github_actions`, `terraform_discovery` | Low (Protected) |
| **17** | `module.github_oidc.aws_iam_policy.terraform_ecr` | Foundation | `module.github_oidc.aws_iam_policy.terraform_ecr` | `terraform state mv` | `module.ecr` | Low (Protected) |
| **18** | `module.github_oidc.aws_iam_role_policy_attachment.terraform_ecr` | Foundation | `module.github_oidc.aws_iam_role_policy_attachment.terraform_ecr` | `terraform state mv` | `github_actions`, `terraform_ecr` | Low (Protected) |
| **19** | `module.github_oidc.aws_iam_policy.terraform_ecs` | Foundation | `module.github_oidc.aws_iam_policy.terraform_ecs` | `terraform state mv` | None | Low (Protected) |
| **20** | `module.github_oidc.aws_iam_role_policy_attachment.terraform_ecs` | Foundation | `module.github_oidc.aws_iam_role_policy_attachment.terraform_ecs` | `terraform state mv` | `github_actions`, `terraform_ecs` | Low (Protected) |
| **21** | `module.github_oidc.aws_iam_policy.terraform_iam` | Foundation | `module.github_oidc.aws_iam_policy.terraform_iam` | `terraform state mv` | None | Low (Protected) |
| **22** | `module.github_oidc.aws_iam_role_policy_attachment.terraform_iam` | Foundation | `module.github_oidc.aws_iam_role_policy_attachment.terraform_iam` | `terraform state mv` | `github_actions`, `terraform_iam` | Low (Protected) |
| **23** | `module.github_oidc.aws_iam_policy.terraform_network` | Foundation | `module.github_oidc.aws_iam_policy.terraform_network` | `terraform state mv` | None | Low (Protected) |
| **24** | `module.github_oidc.aws_iam_role_policy_attachment.terraform_network` | Foundation | `module.github_oidc.aws_iam_role_policy_attachment.terraform_network` | `terraform state mv` | `github_actions`, `terraform_network` | Low (Protected) |
| **25** | `module.vpc.aws_vpc.main` | Application | `module.vpc.aws_vpc.main` | `terraform state mv` | None | Low (Disposable) |
| **26** | `module.vpc.aws_internet_gateway.main` | Application | `module.vpc.aws_internet_gateway.main` | `terraform state mv` | `aws_vpc.main` | Low (Disposable) |
| **27** | `module.vpc.aws_subnet.public[0]` | Application | `module.vpc.aws_subnet.public[0]` | `terraform state mv` | `aws_vpc.main` | Low (Disposable) |
| **28** | `module.vpc.aws_subnet.public[1]` | Application | `module.vpc.aws_subnet.public[1]` | `terraform state mv` | `aws_vpc.main` | Low (Disposable) |
| **29** | `module.vpc.aws_subnet.private[0]` | Application | `module.vpc.aws_subnet.private[0]` | `terraform state mv` | `aws_vpc.main` | Low (Disposable) |
| **30** | `module.vpc.aws_subnet.private[1]` | Application | `module.vpc.aws_subnet.private[1]` | `terraform state mv` | `aws_vpc.main` | Low (Disposable) |
| **31** | `module.vpc.aws_route_table.public` | Application | `module.vpc.aws_route_table.public` | `terraform state mv` | `aws_vpc.main`, `aws_internet_gateway.main` | Low (Disposable) |
| **32** | `module.vpc.aws_route_table_association.public[0]` | Application | `module.vpc.aws_route_table_association.public[0]` | `terraform state mv` | `aws_route_table.public`, `aws_subnet.public[0]` | Low (Disposable) |
| **33** | `module.vpc.aws_route_table_association.public[1]` | Application | `module.vpc.aws_route_table_association.public[1]` | `terraform state mv` | `aws_route_table.public`, `aws_subnet.public[1]` | Low (Disposable) |
| **34** | `module.vpc.aws_eip.nat` | Application | `module.vpc.aws_eip.nat` | `terraform state mv` | None | Low (Disposable) |
| **35** | `module.vpc.aws_nat_gateway.main` | Application | `module.vpc.aws_nat_gateway.main` | `terraform state mv` | `aws_eip.nat`, `aws_subnet.public[0]` | Low (Disposable) |
| **36** | `module.vpc.aws_route_table.private` | Application | `module.vpc.aws_route_table.private` | `terraform state mv` | `aws_vpc.main`, `aws_nat_gateway.main` | Low (Disposable) |
| **37** | `module.vpc.aws_route_table_association.private[0]` | Application | `module.vpc.aws_route_table_association.private[0]` | `terraform state mv` | `aws_route_table.private`, `aws_subnet.private[0]` | Low (Disposable) |
| **38** | `module.vpc.aws_route_table_association.private[1]` | Application | `module.vpc.aws_route_table_association.private[1]` | `terraform state mv` | `aws_route_table.private`, `aws_subnet.private[1]` | Low (Disposable) |
| **39** | `module.alb.aws_security_group.alb` | Application | `module.alb.aws_security_group.alb` | `terraform state mv` | `module.vpc.aws_vpc.main` | Low (Disposable) |
| **40** | `module.alb.aws_lb.main` | Application | `module.alb.aws_lb.main` | `terraform state mv` | `aws_security_group.alb`, `aws_subnet.public[*]` | Low (Disposable) |
| **41** | `module.alb.aws_lb_target_group.main` | Application | `module.alb.aws_lb_target_group.main` | `terraform state mv` | `module.vpc.aws_vpc.main` | Low (Disposable) |
| **42** | `module.alb.aws_lb_listener.http` | Application | `module.alb.aws_lb_listener.http` | `terraform state mv` | `aws_lb.main`, `aws_lb_target_group.main` | Low (Disposable) |
| **43** | `module.ecs.aws_ecs_cluster.main` | Application | `module.ecs.aws_ecs_cluster.main` | `terraform state mv` | None | Low (Disposable) |
| **44** | `module.ecs.aws_cloudwatch_log_group.ecs` | Conditional / App | `module.ecs.aws_cloudwatch_log_group.ecs` | `terraform state mv` | None | Medium (Purged on idle) |
| **45** | `module.ecs.aws_security_group.ecs` | Application | `module.ecs.aws_security_group.ecs` | `terraform state mv` | `module.vpc.aws_vpc.main`, `aws_security_group.alb` | Low (Disposable) |
| **46** | `module.ecs.aws_ecs_task_definition.main` | Application | `module.ecs.aws_ecs_task_definition.main` | `terraform state mv` | Foundation ECR URL & IAM Roles | Medium (Cross-state dependency) |
| **47** | `module.ecs.aws_ecs_service.main` | Application | `module.ecs.aws_ecs_service.main` | `terraform state mv` | `aws_ecs_cluster.main`, `aws_ecs_task_definition.main`, `aws_lb_target_group.main` | Medium (Active workload) |

---

## 4. Preferred State Transfer Strategy

### 4.1 Evaluation of Migration Strategies

1. **Option A: Offline State Surgery via `state pull` -> Local Module `state mv` -> `state push` (RECOMMENDED)**
   - *How it works:* The operator pulls the monolithic state to a local file, executes module-level moves (`module.ecr`, `module.iam`, `module.github_oidc` into Foundation; `module.vpc`, `module.alb`, `module.ecs` into Application), validates the resulting JSON structures, and pushes them to the respective S3 backend keys.
   - *Pros:* Module-level moves transfer all 45 child resources and count instances atomically. It operates entirely offline without touching live AWS infrastructure. The original state remains untouched until explicit push. Zero dual-ownership window.
   - *Cons:* Requires disciplined local file handling.
2. **Option B: Direct Remote `terraform state mv`**
   - *Evaluation:* Terraform does not support moving resources directly between two remote S3 backends across different directories without local state pulling.
3. **Option C: `state rm` + `terraform import` (REJECTED)**
   - *Evaluation:* High risk. Resources become orphaned if imports fail. Requires manually writing 45 import blocks or running 45 CLI import commands with exact AWS IDs. Resource tags and policies are vulnerable to configuration drift.
4. **Option D: HCL `moved` blocks (NOT APPLICABLE)**
   - *Evaluation:* HCL `moved` blocks only operate within a single state file. Terraform does not support `moved` blocks targeting different state backends.

### 4.2 Architectural Advantage of Current Decoupling
Because `terraform/foundation/main.tf` and `terraform/app/main.tf` preserved the **exact module logical names** (`module.ecr`, `module.iam`, `module.github_oidc`, `module.vpc`, `module.alb`, `module.ecs`), **zero resource address renaming is required**. Entire module trees move cleanly using their top-level module address.

---

## 5. Exact Ordered Migration Sequence

```mermaid
sequenceDiagram
    autonumber
    participant Op as Migration Operator
    participant Root as terraform/root (Monolithic)
    participant S3 as AWS S3 Backend
    participant Found as terraform/foundation
    participant App as terraform/app

    Note over Op,S3: Stage 1: Preparation & Safety Freeze
    Op->>Root: 1. Verify Git working tree clean (main)
    Op->>S3: 2. Check no active .tflock objects
    Op->>Root: 3. terraform state pull > monolithic_state.json
    Op->>Op: 4. SHA256 backup to cold storage (vault)

    Note over Op,S3: Stage 2: Local State Partitioning (Offline)
    Op->>Op: 5. state mv module.ecr, iam, github_oidc -> foundation.json
    Op->>Op: 6. state mv module.vpc, alb, ecs -> app.json
    Op->>Op: 7. Validate resource counts (22 Found, 23 App, 0 Root)

    Note over Op,S3: Stage 3: Remote State Upload & Plan Verification
    Op->>Found: 8. terraform init (sa-east-1)
    Op->>Found: 9. terraform state push foundation.json
    Op->>Found: 10. terraform plan (Assert: 0 to add, 0 to change, 0 to destroy)

    Op->>App: 11. terraform init (sa-east-1)
    Op->>App: 12. terraform state push app.json
    Op->>App: 13. terraform plan (Assert: 0 to add, 0 to change, 0 to destroy)

    Note over Op,S3: Stage 4: Decommissioning Monolithic Root
    Op->>S3: 14. Archive finsight/production/terraform.tfstate
```

### Detailed Step-by-Step Procedure

#### Step 1: CI/CD & Deployment Freeze
- **Objective:** Prevent concurrent workflow runs from modifying infrastructure.
- **Precondition:** No active GitHub Actions runs on `main`.
- **Directory:** Repository root
- **Verification:** GitHub Actions dashboard confirms 0 running jobs; team alerted.
- **Abort Condition:** Active deployment running.

#### Step 2: Working Tree Cleanliness Check
- **Objective:** Ensure working tree has no uncommitted changes.
- **Precondition:** Git repository on branch `main`.
- **Directory:** Repository root
- **Command:** `git status`
- **Expected Output:** `working tree clean` (or untracked documentation only).
- **Abort Condition:** Uncommitted code changes.

#### Step 3: Secure State Pull & Backup Creation
- **Objective:** Extract the live monolithic state and create immutable backups.
- **Precondition:** AWS credentials configured with read access to S3 state bucket.
- **Directory:** `terraform/root`
- **Commands (Documentation Only):**
  ```bash
  cd terraform/root
  terraform state pull > ../../state_backup/monolithic_state_$(date +%Y%m%d_%H%M%S).json
  cp ../../state_backup/monolithic_state_*.json ../../state_backup/monolithic_state_pristine.json
  shasum -a 256 ../../state_backup/monolithic_state_pristine.json > ../../state_backup/checksum.sha256
  ```
- **Verification:** Checksum generated; JSON file is non-empty and contains 45 resources.
- **Abort Condition:** Empty state pulled or S3 connection failure.

#### Step 4: Verify AWS Identity & Region
- **Objective:** Confirm AWS execution context matches production.
- **Directory:** Repository root
- **Command:** `aws sts get-caller-identity`
- **Expected Output:** Account `575458732659`, Region `sa-east-1`.
- **Abort Condition:** Different account ID.

#### Step 5: Verify S3 State Locks
- **Objective:** Ensure no active locks exist on production state.
- **Directory:** Repository root
- **Command:** `aws s3 ls s3://finsight-finops-tfstate-locking-file/finsight/production/`
- **Verification:** `terraform.tfstate.tflock` does NOT exist.
- **Abort Condition:** `.tflock` exists (indicates a running process or stuck lock).

#### Step 6: Confirm Source Inventory
- **Objective:** Verify root state matches code definitions.
- **Directory:** `terraform/root`
- **Command:** `terraform state list`
- **Verification:** Exactly 45 resource lines listed (22 Foundation, 23 Application).
- **Abort Condition:** Resource count discrepancy.

#### Step 7: Initialize Foundation Target State
- **Objective:** Prepare target Foundation working directory and S3 backend key.
- **Directory:** `terraform/foundation`
- **Command:** `terraform init`
- **Verification:** Backend initialized to `finsight/foundation/terraform.tfstate`.
- **Abort Condition:** S3 initialization error.

#### Step 8: Initialize Application Target State
- **Objective:** Prepare target Application working directory.
- **Directory:** `terraform/app`
- **Command:** `terraform init -backend=true`
- **Verification:** Backend initialized to `finsight/app/terraform.tfstate`.

#### Step 9: Execute Module State Transfers (Offline)
- **Objective:** Atomically split `monolithic_state.json` into `foundation_state.json` and `app_state.json`.
- **Directory:** `state_backup/`
- **Commands (Documentation Only):**
  ```bash
  cp monolithic_state_pristine.json working_state.json

  # Move Foundation Modules
  terraform state mv -state=working_state.json -state-out=foundation_state.json module.ecr module.ecr
  terraform state mv -state=working_state.json -state-out=foundation_state.json module.iam module.iam
  terraform state mv -state=working_state.json -state-out=foundation_state.json module.github_oidc module.github_oidc

  # Move Application Modules
  terraform state mv -state=working_state.json -state-out=app_state.json module.vpc module.vpc
  terraform state mv -state=working_state.json -state-out=app_state.json module.alb module.alb
  terraform state mv -state=working_state.json -state-out=app_state.json module.ecs module.ecs
  ```
- **Verification:** `working_state.json` has 0 resources remaining; `foundation_state.json` has 22; `app_state.json` has 23.
- **Abort Condition:** Any `state mv` error.

#### Step 10: Push Foundation State to S3
- **Objective:** Upload partition to `finsight/foundation/terraform.tfstate`.
- **Directory:** `terraform/foundation`
- **Command:** `terraform state push ../../state_backup/foundation_state.json`
- **Verification:** S3 state updated; `terraform state list` shows 22 resources.

#### Step 11: Verify Foundation Dry-Run Plan
- **Objective:** Confirm Foundation state perfectly matches code with 0 changes.
- **Directory:** `terraform/foundation`
- **Command:** `terraform plan`
- **Expected Output:** `No changes. Your infrastructure matches the configuration.`
- **Abort Condition:** Any resource marked `to add`, `to destroy`, or `to change`.

#### Step 12: Push Application State to S3
- **Objective:** Upload partition to `finsight/app/terraform.tfstate`.
- **Directory:** `terraform/app`
- **Command:** `terraform state push ../../state_backup/app_state.json`
- **Verification:** S3 state updated; `terraform state list` shows 23 resources.

#### Step 13: Verify Application Dry-Run Plan
- **Objective:** Confirm Application state perfectly matches code with 0 changes.
- **Directory:** `terraform/app`
- **Command:** `terraform plan -var="image_tag=v1"`
- **Expected Output:** `No changes. Your infrastructure matches the configuration.`
- **Abort Condition:** Any resource marked `to add`, `to destroy`, or `to change`.

#### Step 14: Archive Monolithic State & Resume CI/CD
- **Objective:** Prevent monolithic root from ever modifying migrated resources.
- **Directory:** Repository root
- **Command:** Tag repository commit `state-separation-complete-v1`. Update CI/CD pipelines in Phase 3.

---

## 6. Command Reference (Documentation Only)

> [!CAUTION]
> These commands are documented for Phase 2 execution. **DO NOT EXECUTE IN THIS PHASE.**

```bash
# -------------------------------------------------------------
# STAGE 1: BACKUP MONOLITHIC STATE
# -------------------------------------------------------------
mkdir -p state_migration_backup
cd terraform/root
terraform state pull > ../../state_migration_backup/production_root_state.json
cp ../../state_migration_backup/production_root_state.json ../../state_migration_backup/production_root_state_backup.json

# -------------------------------------------------------------
# STAGE 2: SPLIT STATE VIA MODULE-LEVEL MOVE
# -------------------------------------------------------------
cd ../../state_migration_backup

# Extract Foundation Modules
terraform state mv -state=production_root_state.json -state-out=foundation.tfstate module.ecr module.ecr
terraform state mv -state=production_root_state.json -state-out=foundation.tfstate module.iam module.iam
terraform state mv -state=production_root_state.json -state-out=foundation.tfstate module.github_oidc module.github_oidc

# Extract Application Modules
terraform state mv -state=production_root_state.json -state-out=app.tfstate module.vpc module.vpc
terraform state mv -state=production_root_state.json -state-out=app.tfstate module.alb module.alb
terraform state mv -state=production_root_state.json -state-out=app.tfstate module.ecs module.ecs

# -------------------------------------------------------------
# STAGE 3: PUSH TO INDEPENDENT BACKENDS
# -------------------------------------------------------------
# Foundation
cd ../terraform/foundation
terraform init
terraform state push ../../state_migration_backup/foundation.tfstate
terraform plan

# Application
cd ../app
terraform init
terraform state push ../../state_migration_backup/app.tfstate
terraform plan -var="image_tag=v1"
```

---

## 7. Cross-State Dependency Design

| Output Name | Producer Tier | Consumer Tier | Access Mechanism | Security & Coupling Rationale |
|---|---|---|---|---|
| `ecr_repository_url` | Foundation (`module.ecr`) | Application (`module.ecs`) | `terraform_remote_state` | Single source of truth. Read via S3 state; fallback variable override available. |
| `execution_role_arn` | Foundation (`module.iam`) | Application (`module.ecs`) | `terraform_remote_state` | Immutable IAM ARN. Decouples task execution permissions from disposable compute. |
| `task_role_arn` | Foundation (`module.iam`) | Application (`module.ecs`) | `terraform_remote_state` | Least-privilege container permissions preserved across idle cycles. |
| `alb_dns_name` | Application (`module.alb`) | External / CI/CD | Terraform Output | Dynamically exported upon every restore. Never hardcoded. |
| `ecs_cluster_name` | Application (`module.ecs`) | Foundation (`github_oidc`) | Input Variable Default | Decoupled via `var.ecs_cluster_name = "finsight-finops-cluster"`. Eliminates reverse dependency! |

---

## 8. IAM and Pipeline Access Matrix

### 8.1 Pipeline Access Scope

| Pipeline / Role | Production Key (`finsight/production/*`) | Foundation Key (`finsight/foundation/*`) | Application Key (`finsight/app/*`) | Permitted AWS Actions |
|---|---|---|---|---|
| **Deploy Pipeline (Future)** | None (Decommissioned) | Read-Only (`s3:GetObject`) | Read / Write (`GetObject`, `PutObject`, `tflock`) | ECS deploy, ECR push, ALB/VPC updates |
| **Idle Pipeline (Future)** | None | Denied | Read / Write / Delete | Purge VPC, NAT, ALB, ECS service |
| **Restore Pipeline (Future)**| None | Read-Only (`s3:GetObject`) | Read / Write | Provision VPC, NAT, ALB, ECS service |

### 8.2 Least-Privilege Role Recommendation
Currently, `finsight-finops-github-actions-role` holds permissions across all state keys. For production-grade security, the Idle pipeline should assume a scoped session policy restricting S3 and IAM actions:
- Explicit Deny on `s3:PutObject` or `s3:DeleteObject` for `finsight/foundation/*`.
- Explicit Deny on `ecr:DeleteRepository`, `iam:DeleteRole`, `iam:DeletePolicy`.

---

## 9. Backup & Rollback Procedures

### 9.1 Immediate Abort Triggers
State migration must halt immediately if:
1. `terraform state pull` produces an empty file or returns an HTTP 403/404 error.
2. `terraform plan` in Foundation or Application indicates **any resource to destroy or recreate**.
3. AWS STS returns an unexpected account ID.
4. An active `.tflock` file is discovered in S3.

### 9.2 Complete Rollback Procedure
If any failure occurs before decommissioning root:
1. Delete local target state files: `rm -f state_migration_backup/*.tfstate`.
2. Restore monolithic state to S3:
   ```bash
   cd terraform/root
   terraform state push ../../state_migration_backup/production_root_state_backup.json
   ```
3. Run verification plan:
   ```bash
   terraform plan -var="image_tag=v1"
   ```
   Confirm `0 to add, 0 to change, 0 to destroy`.
4. Delete any partial state objects created in `finsight/foundation/` or `finsight/app/`.

---

## 10. Migration Risk Score

### Overall Risk Rating: **LOW TO MEDIUM (Managed Risk)**

| Risk Evaluation Dimension | Score | Analysis |
|---|---|---|
| **Resource Count** | Medium | 45 resources total. Handled via 6 top-level module moves rather than 45 manual moves. |
| **Dependency Decoupling** | Low | Unidirectional dependency (App reads Foundation; Foundation has zero App dependencies). |
| **Backend Locking** | Low | Native S3 lockfiles (`use_lockfile = true`) prevent concurrent mutation. |
| **State Ownership** | Low | 1-to-1 module hierarchy alignment ensures zero internal address renames. |
| **IAM Access** | Low | Verified in Phase 1D; GitHub Actions role already permits all three state keys. |
| **Production Availability** | Low | State surgery is 100% offline. Live AWS resources remain continuously active during migration. |
| **Rollback Complexity** | Low | Instant rollback via single `terraform state push` of the pristine root backup. |

---

## 11. Go / No-Go Checklist (For Phase 2)

Before executing Phase 2 state migration, all checklist items must be checked:

- [ ] **Freeze Window Active:** PR merges to `main` paused; CI/CD runs inactive.
- [ ] **Working Tree Verified:** `git status` shows clean tree on `main`.
- [ ] **State Backed Up:** Pristine JSON state pulled and SHA256 checksum recorded.
- [ ] **AWS Context Confirmed:** `aws sts get-caller-identity` returns Account `575458732659` in `sa-east-1`.
- [ ] **No Stuck Locks:** Verified no `.tflock` exists in S3 state bucket.
- [ ] **Offline Move Verified:** Local move produces exactly 22 Foundation and 23 Application resources.
- [ ] **Zero-Diff Plan Confirmed:** Both `foundation` and `app` dry-run plans report `0 to add, 0 to change, 0 to destroy`.

---

## 12. Unresolved Decisions for Project Alignment

1. **CloudWatch Log Group Retention:**
   Currently `/ecs/finsight-finops` is owned by Application (`module.ecs`) and will be deleted on idle destroy. If historical container logs must survive idle periods, moving the log group resource to Foundation should be scheduled after Phase 2.
2. **ALB Ephemeral DNS Alias:**
   Every restore provisions a new ALB DNS name. A Route 53 alias record or dynamic webhook should be scheduled for the Restore pipeline.
