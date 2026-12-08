variable "aws_region" {
  description = "AWS region where the Terraform state bucket is created."
  type        = string
  default     = "ap-south-1"

  validation {
    condition     = var.aws_region == "ap-south-1"
    error_message = "This project is configured to use ap-south-1."
  }
}

variable "state_bucket_name" {
  description = "Globally unique S3 bucket name for Terraform state."
  type        = string

  validation {
    condition = (
      length(var.state_bucket_name) >= 3 &&
      length(var.state_bucket_name) <= 63 &&
      can(regex("^[a-z0-9][a-z0-9.-]*[a-z0-9]$", var.state_bucket_name)) &&
      !strcontains(var.state_bucket_name, "..") &&
      !strcontains(var.state_bucket_name, ".-") &&
      !strcontains(var.state_bucket_name, "-.")
    )
    error_message = "Use a 3-63 character lowercase S3 bucket name with letters, numbers, dots, or hyphens; it must start and end with a letter or number."
  }
}

variable "tags" {
  description = "Tags applied to resources created by this bootstrap."
  type        = map(string)
  default = {
    Project     = "terraform-eks-platform"
    Environment = "bootstrap"
    ManagedBy   = "Terraform"
  }
}
