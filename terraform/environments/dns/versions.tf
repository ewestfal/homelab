terraform {
  required_version = "~> 1.13.0"

  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "5.30.0"
    }
  }

  # State lives outside this public repo. Point it at the private config repo:
  #   tofu init -backend-config="path=$HOMELAB_CONFIG/state/dns.tfstate"
  backend "local" {}

  # State and saved plans are encrypted at rest. The key provider is NOT defined here:
  # it is supplied at runtime through the TF_ENCRYPTION environment variable (merged with
  # this block), so the passphrase never becomes an OpenTofu variable and can't appear in
  # plans or `tofu show -json` output. scripts/tofu sets it from the password manager:
  #
  #   key_provider "pbkdf2" "state" {
  #     passphrase = "<at least 16 characters>"
  #   }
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
