# ==============================================================================
# FinSight Application - Foundation Remote State & Resolution
#
# DEPENDENCY NOTE:
# This data source requires the Foundation state object ("finsight/foundation/terraform.tfstate")
# to exist in S3 (bucket: var.foundation_state_bucket).
# If the Foundation state has not been initialized and applied, Terraform's state refresh
# phase will fail with "NoSuchKey: The specified key does not exist" before any local
# expressions or check assertions are evaluated. try() cannot catch S3 backend/data-source
# loading failures during the refresh phase.
#
# Primary resolution order:
# 1. Foundation remote-state outputs (primary source)
# 2. Explicit variable overrides (optional fallback for testing, migration, or decoupling)
# ==============================================================================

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
  # 1. Safely extract raw outputs from Foundation remote state using try()
  # (handles cases where the state object exists but specific output attributes are missing/null)
  foundation_ecr_repository_url = try(data.terraform_remote_state.foundation.outputs.ecr_repository_url, null)
  foundation_execution_role_arn = try(data.terraform_remote_state.foundation.outputs.execution_role_arn, null)
  foundation_task_role_arn      = try(data.terraform_remote_state.foundation.outputs.task_role_arn, null)

  # 2. Primary Source Resolution:
  # Foundation remote-state outputs are used as the primary source.
  # Explicit variable overrides are only consulted if the remote state output is null or empty ("").
  # If neither provides a non-null, non-empty value, the local resolves to null.
  # This avoids the fatal HCL crash caused by coalesce() when all arguments are null/empty.
  ecr_repository_url = (
    local.foundation_ecr_repository_url != null && local.foundation_ecr_repository_url != ""
    ? local.foundation_ecr_repository_url
    : (var.ecr_repository_url_override != null && var.ecr_repository_url_override != "" ? var.ecr_repository_url_override : null)
  )

  execution_role_arn = (
    local.foundation_execution_role_arn != null && local.foundation_execution_role_arn != ""
    ? local.foundation_execution_role_arn
    : (var.execution_role_arn_override != null && var.execution_role_arn_override != "" ? var.execution_role_arn_override : null)
  )

  task_role_arn = (
    local.foundation_task_role_arn != null && local.foundation_task_role_arn != ""
    ? local.foundation_task_role_arn
    : (var.task_role_arn_override != null && var.task_role_arn_override != "" ? var.task_role_arn_override : null)
  )
}

# ==============================================================================
# Dependency Validations (Check Block)
#
# Validates that required Foundation dependencies are resolved before applying.
# Produces clear, actionable error messages if required Foundation resources are missing.
# ==============================================================================

check "foundation_dependency_validation" {
  assert {
    condition     = local.ecr_repository_url != null && local.ecr_repository_url != ""
    error_message = "CRITICAL: ECR repository URL could not be resolved. Ensure 'terraform/foundation' has been applied and exports 'ecr_repository_url', or provide a valid 'ecr_repository_url_override'."
  }

  assert {
    condition     = local.execution_role_arn != null && local.execution_role_arn != ""
    error_message = "CRITICAL: ECS execution role ARN could not be resolved. Ensure 'terraform/foundation' has been applied and exports 'execution_role_arn', or provide a valid 'execution_role_arn_override'."
  }

  assert {
    condition     = local.task_role_arn != null && local.task_role_arn != ""
    error_message = "CRITICAL: ECS task role ARN could not be resolved. Ensure 'terraform/foundation' has been applied and exports 'task_role_arn', or provide a valid 'task_role_arn_override'."
  }
}
