module "vpc" {
  source = "../../modules/vpc"
}

module "backend" {
  source = "../../modules/backend"
}

module "IAM" {
  source                          = "../../modules/IAM"
  aws_ecr_repository_frontend_arn = module.ecr.aws_ecr_repository_frontend_arn
  aws_ecr_repository_backend_arn  = module.ecr.aws_ecr_repository_backend_arn
}

module "eks" {
  source                       = "../../modules/eks"
  private_subnet_ids           = module.vpc.private_subnet_ids
  aws_eks_cluster_role_arn     = module.IAM.aws_eks_cluster_role_arn
  aws_iam_role_worker_role_arn = module.IAM.aws_iam_role_worker_role_arn
  principal_arn                = "arn:aws:iam::006209503118:user/ahmmedtarek"
  policy_arn                   = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
}

module "ecr" {
  source = "../../modules/ecr"
}

module "sg" {
  source     = "../../modules/security-groups"
  aws_vpc_id = module.vpc.aws_vpc_id
}

module "RDS" {
  source            = "../../modules/Rds"
  aws_subnet_1      = "subnet-0e99174106ba3fd33"
  aws_subnet_2      = "subnet-0195961bbef7670e5"
  db_name           = "postgres"
  db_password       = "postgres123"
  db_username       = "postgres123"
  db_port           = "5432"
  security_group_id = module.sg.security_group_id
}
