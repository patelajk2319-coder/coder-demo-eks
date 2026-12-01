variable "provisioner_replicas" {
  description = "Number of provisioner daemon replicas (concurrent workspace builds)"
  type        = number
  default     = 1
}

# Must match the platform's Coder version — the build protocol isn't
# forward-compatible, so a mismatch fails registration outright.
variable "coder_version" {
  description = "coder-provisioner chart version — must match terraform/coder's coder_version"
  type        = string
  default     = "2.36.5"
}

variable "tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
  default = {
    project     = "coder-team-demo"
    managed-by  = "terraform"
    environment = "demo"
  }
}
