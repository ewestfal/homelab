# --- Secrets (injected from the password manager; never put these in a tfvars file) ---

variable "state_passphrase" {
  description = "Passphrase for state and plan encryption (at least 16 characters). Set via TF_VAR_state_passphrase."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 16
    error_message = "state_passphrase must be at least 16 characters."
  }
}

# --- Proxmox ---

variable "proxmox_endpoint" {
  description = "Proxmox API URL, e.g. https://192.0.2.10:8006/ (no /api2/json)."
  type        = string
}

variable "proxmox_node" {
  description = "Proxmox node name."
  type        = string
}

variable "iac_pool_id" {
  description = "Resource pool for OpenTofu-managed guests (created during bootstrap)."
  type        = string
}

variable "vm_datastore_id" {
  description = "Datastore for VM disks and cloud-init drives."
  type        = string
}

variable "network_bridge" {
  description = "Linux bridge that guests attach to."
  type        = string
}

variable "image_datastore_id" {
  description = "Directory datastore with `import` content, where cloud images are downloaded."
  type        = string
}

variable "cloud_image" {
  description = "Cloud image to download (pin a dated build and its published checksum)."
  type = object({
    url                = string
    file_name          = string
    checksum           = string
    checksum_algorithm = optional(string, "sha512")
  })
}

# --- Shared guest settings ---

variable "ipv4_gateway" {
  description = "IPv4 default gateway for guests."
  type        = string
}

variable "dns_servers" {
  description = "DNS servers for guests."
  type        = list(string)
}

variable "admin_username" {
  description = "Admin user created by cloud-init on each guest."
  type        = string
}

variable "ssh_public_keys" {
  description = "SSH public keys allowed to log in as the admin user."
  type        = list(string)
}

# --- Reverse proxy VM ---

variable "reverse_proxy" {
  description = "Reverse proxy VM settings."
  type = object({
    vm_id        = number
    name         = optional(string, "reverse-proxy")
    ipv4_address = string # CIDR, e.g. 192.0.2.20/24
    cpu_cores    = optional(number, 1)
    memory_mb    = optional(number, 1024)
    disk_size_gb = optional(number, 8)
  })
}
