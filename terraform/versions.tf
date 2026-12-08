terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # State stays on your laptop for now. In step 5 we move it to S3
  # so GitHub Actions can run Terraform too.
}
