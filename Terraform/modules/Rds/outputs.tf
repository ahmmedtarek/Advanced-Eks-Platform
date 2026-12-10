output "master_user_secret_arn" {
  value = try(aws_db_instance.postgres.master_user_secret[0].secret_arn, null)
}

output "address" {
  value = aws_db_instance.postgres.address
}