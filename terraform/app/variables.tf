variable "region" {
  description = "AWS region for FinSight Application resources"
  type        = string
  default     = "sa-east-1"
}

variable "project_name" {
  description = "Project name prefix used for resource naming"
  type        = string
  default     = "finsight-finops"
}

variable "vpc_cidr" {
  description = "CIDR block for the Application VPC"
  type        = string
  default     = "10.20.0.0/16"
}

variable "image_tag" {
  description = "Docker image tag to deploy to ECS"
  type        = string
  default     = "v1"
}

variable "cpu" {
  description = "CPU units for the ECS Fargate task (512 = 0.5 vCPU)"
  type        = number
  default     = 512
}

variable "memory" {
  description = "Memory for the ECS Fargate task (1024 = 1 GB)"
  type        = number
  default     = 1024
}

variable "desired_count" {
  description = "Desired number of running ECS task instances"
  type        = number
  default     = 1
}

variable "foundation_state_bucket" {
  description = "S3 bucket name where Foundation state is stored"
  type        = string
  default     = "finsight-finops-tfstate-locking-file"
}

variable "foundation_state_key" {
  description = "S3 object key for the Foundation state file"
  type        = string
  default     = "finsight/foundation/terraform.tfstate"
}

variable "ecr_repository_url_override" {
  description = "Optional fallback override for ECR repository URL if Foundation remote state is unavailable or decoupled. Must be a valid ECR repository URL format."
  type        = string
  default     = null

  validation {
    condition     = var.ecr_repository_url_override == null || can(regex("^[0-9]{12}\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com/.+$", var.ecr_repository_url_override))
    error_message = "The ecr_repository_url_override must be null or a valid ECR URL (e.g. 575458732659.dkr.ecr.sa-east-1.amazonaws.com/finsight-finops)."
  }
}

variable "execution_role_arn_override" {
  description = "Optional fallback override for ECS task execution role ARN if Foundation remote state is unavailable. Must be a valid IAM role ARN."
  type        = string
  default     = null

  validation {
    condition     = var.execution_role_arn_override == null || can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:role/.+$", var.execution_role_arn_override))
    error_message = "The execution_role_arn_override must be null or a valid IAM role ARN (e.g. arn:aws:iam::575458732659:role/finsight-finops-ecs-execution-role)."
  }
}

variable "task_role_arn_override" {
  description = "Optional fallback override for ECS task role ARN if Foundation remote state is unavailable. Must be a valid IAM role ARN."
  type        = string
  default     = null

  validation {
    condition     = var.task_role_arn_override == null || can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:role/.+$", var.task_role_arn_override))
    error_message = "The task_role_arn_override must be null or a valid IAM role ARN (e.g. arn:aws:iam::575458732659:role/finsight-finops-ecs-task-role)."
  }
}
