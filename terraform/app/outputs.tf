output "vpc_id" {
  description = "ID of the Application VPC"
  value       = module.vpc.vpc_id
}

output "public_subnet_ids" {
  description = "List of public subnet IDs in the Application VPC"
  value       = module.vpc.public_subnet_ids
}

output "private_subnet_ids" {
  description = "List of private subnet IDs in the Application VPC"
  value       = module.vpc.private_subnet_ids
}

output "nat_gateway_id" {
  description = "ID of the NAT Gateway"
  value       = module.vpc.nat_gateway_id
}

output "alb_dns_name" {
  description = "DNS name of the Application Load Balancer"
  value       = module.alb.alb_dns_name
}

output "alb_arn" {
  description = "ARN of the Application Load Balancer"
  value       = module.alb.alb_arn
}

output "alb_security_group_id" {
  description = "Security group ID for the Application Load Balancer"
  value       = module.alb.alb_security_group_id
}

output "target_group_arn" {
  description = "ARN of the Application Target Group"
  value       = module.alb.target_group_arn
}

output "ecs_cluster_name" {
  description = "Name of the ECS cluster"
  value       = module.ecs.cluster_name
}

output "ecs_service_name" {
  description = "Name of the ECS service"
  value       = module.ecs.service_name
}

output "ecs_task_definition_arn" {
  description = "ARN of the ECS task definition"
  value       = module.ecs.task_definition_arn
}

output "ecs_security_group_id" {
  description = "Security group ID for ECS tasks"
  value       = module.ecs.ecs_security_group_id
}

output "ecs_log_group_name" {
  description = "CloudWatch log group name for FinSight ECS container logs"
  value       = module.ecs.log_group_name
}

output "finsight_alb_url" {
  description = "Public HTTP URL for the FinSight Streamlit application"
  value       = "http://${module.alb.alb_dns_name}"
}
