# Authentication: no keys in configuration, variables or state. The provider uses the
# AWS_PROFILE named in the private <env>.env.tpl, which should be a credential_process profile
# wrapping a short-lived `aws login` session (see docs/alexa-smart-home.md).
provider "aws" {
  region = var.region

  # Refuse to touch any account but the intended one, whatever profile is active.
  allowed_account_ids = [var.account_id]

  default_tags {
    tags = {
      ManagedBy = "OpenTofu"
      Project   = "homelab"
    }
  }
}
