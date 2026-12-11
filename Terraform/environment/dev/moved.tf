moved {
  from = module.IAM.aws_iam_openid_connect_provider.ebs_csi
  to   = module.eks_addons.aws_iam_openid_connect_provider.eks
}
moved {
  from = module.IAM.aws_iam_role.ebs_csi
  to   = module.eks_addons.aws_iam_role.ebs_csi
}
moved {
  from = module.IAM.aws_iam_role_policy_attachment.ebs_csi
  to   = module.eks_addons.aws_iam_role_policy_attachment.ebs_csi
}
moved {
  from = module.IAM.aws_eks_addon.ebs_csi
  to   = module.eks_addons.aws_eks_addon.ebs_csi
}
moved {
  from = module.IAM.aws_iam_policy.lbc
  to   = module.eks_addons.aws_iam_policy.lbc
}
moved {
  from = module.IAM.aws_iam_role.lbc
  to   = module.eks_addons.aws_iam_role.lbc
}
moved {
  from = module.IAM.aws_iam_role_policy_attachment.lbc
  to   = module.eks_addons.aws_iam_role_policy_attachment.lbc
}
moved {
  from = module.IAM.aws_iam_role.vpc_cni
  to   = module.eks_addons.aws_iam_role.vpc_cni
}
moved {
  from = module.IAM.aws_iam_role_policy_attachment.vpc_cni
  to   = module.eks_addons.aws_iam_role_policy_attachment.vpc_cni
}
moved {
  from = module.IAM.aws_eks_addon.vpc_cni
  to   = module.eks_addons.aws_eks_addon.vpc_cni
}