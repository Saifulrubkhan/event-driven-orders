provider "aws" {
  region  = var.region
  profile = "admin"

  # Every resource gets these tags, so Cost Explorer can show
  # exactly what this project costs.
  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "terraform"
    }
  }
}
