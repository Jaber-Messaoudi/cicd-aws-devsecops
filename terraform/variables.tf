variable "region" {
  type    = string
  default = "eu-west-3"
}

variable "project" {
  type    = string
  default = "cicd-devsecops"
}

variable "admin_public_key" {
  type        = string
  description = "SSH public key used by the operator through SSM."
}

variable "app_allowed_cidrs" {
  type        = list(string)
  description = "CIDRs allowed to reach the application on port 30080."

  validation {
    condition     = length(var.app_allowed_cidrs) > 0
    error_message = "Provide at least one CIDR, for example your public IP with /32."
  }
}
