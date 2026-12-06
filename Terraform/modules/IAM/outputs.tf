output "aws_eks_cluster_role_arn" {
    value = aws_iam_role.cluster_role.arn
}

output "aws_iam_role_worker_role_arn" {
    value = aws_iam_role.worker_role.arn
}

output "aws_iam_role_lbc_role_arn" {
    value = aws_iam_role.lbc.arn
}

output "iam_user_name" {
  value = aws_iam_user.github_actions.name
}

output "iam_user_arn" {
  value = aws_iam_user.github_actions.arn
}

output "access_key_id" {
  value     = aws_iam_access_key.github_actions.id
  sensitive = true
}

output "secret_access_key" {
  value     = aws_iam_access_key.github_actions.secret
  sensitive = true
}

output "iam_role_arn" {
  value = aws_iam_role.github_actions.arn
}
