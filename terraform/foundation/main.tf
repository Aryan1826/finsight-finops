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
