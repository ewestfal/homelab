terraform {
  required_version = "~> 1.13.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.75.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "2.8.1"
    }
  }

  # State lives outside this public repo. Point it at the private config repo:
  #   tofu init -backend-config="path=$HOMELAB_CONFIG/state/aws.tfstate"
  backend "local" {}

  # State and saved plans are encrypted at rest. The key provider is supplied at runtime
  # through TF_ENCRYPTION (see scripts/tofu and terraform/environments/dns/versions.tf).
  encryption {
    method "aes_gcm" "state" {
      keys = key_provider.pbkdf2.state
    }

    state {
      method   = method.aes_gcm.state
      enforced = true
    }

    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }
}
