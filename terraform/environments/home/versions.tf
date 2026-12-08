terraform {
  required_version = "~> 1.13.0"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "0.125.1"
    }
  }

  # State lives outside this public repo. Point it at the private config repo:
  #   tofu init -backend-config="path=$HOMELAB_CONFIG/state/home.tfstate"
  backend "local" {}

  # State and saved plans are encrypted at rest. The passphrase comes from the
  # password manager at runtime (TF_VAR_state_passphrase); it is never stored in either repo.
  encryption {
    key_provider "pbkdf2" "state" {
      passphrase = var.state_passphrase
    }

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
