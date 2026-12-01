output "coder_access_url" {
  description = "Coder's internal NLB hostname — read by terraform/cluster/team-provisioner"
  value       = var.coder_access_url
}
