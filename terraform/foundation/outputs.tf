output "ecr_repository_url" {
  description = "URL of the Amazon ECR repository for FinSight Docker images"
  value       = module.ecr.repository_url
}

output "ecr_repository_arn" {
  description = "ARN of the Amazon ECR repository"
  value       = module.ecr.repository_arn
}

output "ecr_repository_name" {
  description = "Name of the Amazon ECR repository"
  value       = module.ecr.repository_name
}

output "execution_role_arn" {
  description = "ARN of the ECS task execution IAM role"
  value       = module.iam.execution_role_arn
}

output "execution_role_name" {
  description = "Name of the ECS task execution IAM role"
  value       = module.iam.execution_role_name
}

output "task_role_arn" {
  description = "ARN of the ECS task IAM role"
  value       = module.iam.task_role_arn
}

output "task_role_name" {
  description = "Name of the ECS task IAM role"
  value       = module.iam.task_role_name
}

output "github_actions_role_arn" {
  description = "ARN of the IAM role assumed by GitHub Actions via OIDC"
  value       = module.github_oidc.github_actions_role_arn
}

output "github_actions_role_name" {
  description = "Name of the IAM role assumed by GitHub Actions via OIDC"
  value       = module.github_oidc.github_actions_role_name
}

output "oidc_provider_arn" {
  description = "ARN of the GitHub OIDC provider in IAM"
  value       = module.github_oidc.oidc_provider_arn
}
