output "windows_workspace_instance_profile_name" {
  description = "IAM instance profile name for coder-template-windows's aws_instance (SSM Session Manager access)"
  value       = aws_iam_instance_profile.windows_workspace_instance.name
}
