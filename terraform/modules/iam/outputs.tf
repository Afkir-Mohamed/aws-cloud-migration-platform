output "migration_team_role_arn" {
  value = aws_iam_role.migration_team.arn
}

output "sre_readonly_role_arn" {
  value = aws_iam_role.sre_readonly.arn
}
