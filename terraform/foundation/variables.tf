variable "region" {
  description = "AWS region for FinSight Foundation resources"
  type        = string
  default     = "sa-east-1"
}

variable "project_name" {
  description = "Project name prefix used for resource naming"
  type        = string
  default     = "finsight-finops"
}

variable "ecr_repository_name" {
  description = "Name of the Amazon ECR private repository"
  type        = string
  default     = "finsight-finops"
}

variable "github_owner" {
  description = "GitHub repository owner (user or organization)"
  type        = string
  default     = "Aryan1826"
}

variable "github_repository" {
  description = "GitHub repository name"
  type        = string
  default     = "finsight-finops"
}

variable "github_branch" {
  description = "Primary GitHub branch allowed to assume the OIDC role"
  type        = string
  default     = "main"
}

variable "ecs_cluster_name" {
  description = "Name of the ECS cluster (passed to OIDC module for compatibility)"
  type        = string
  default     = "finsight-finops-cluster"
}

variable "ecs_service_name" {
  description = "Name of the ECS service (passed to OIDC module for compatibility)"
  type        = string
  default     = "finsight-finops-service"
}
