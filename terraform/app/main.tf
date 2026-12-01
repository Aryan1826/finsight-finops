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
