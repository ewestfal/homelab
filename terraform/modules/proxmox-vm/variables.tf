variable "name" {
  description = "VM name (also the cloud-init hostname)."
  type        = string
}

variable "description" {
  description = "VM description shown in the Proxmox UI."
  type        = string
  default     = "Managed by OpenTofu"
}

variable "tags" {
  description = "Proxmox tags."
  type        = list(string)
  default     = ["opentofu"]
}

variable "node_name" {
  description = "Proxmox node to create the VM on."
  type        = string
}

variable "vm_id" {
  description = "Proxmox VM ID."
  type        = number
}

variable "pool_id" {
  description = "Resource pool the VM belongs to. The OpenTofu token's VM permissions are scoped to this pool."
  type        = string
}

variable "cpu_cores" {
  description = "Number of vCPU cores."
  type        = number
  default     = 1
}

variable "cpu_type" {
  description = "QEMU CPU type, e.g. host or x86-64-v2-AES."
  type        = string
  default     = "host"
}

variable "memory_mb" {
  description = "Dedicated memory in MiB."
  type        = number
  default     = 1024
}

variable "disk_datastore_id" {
  description = "Datastore for the VM's boot disk."
  type        = string
}

variable "disk_size_gb" {
  description = "Boot disk size in GiB (must be at least the cloud image's virtual size)."
  type        = number
  default     = 8
}

variable "cloud_image_file_id" {
  description = "Volume ID of the cloud image to import as the boot disk, e.g. <storage>:import/<file>.qcow2."
  type        = string
}

variable "cloudinit_datastore_id" {
  description = "Datastore for the cloud-init drive."
  type        = string
}

variable "network_bridge" {
  description = "Linux bridge for the VM's NIC."
  type        = string
}

variable "network_firewall" {
  description = "Enable the Proxmox firewall on the VM's NIC."
  type        = bool
  default     = true
}

variable "ipv4_address" {
  description = "Static IPv4 address in CIDR notation."
  type        = string

  validation {
    condition     = can(cidrhost(var.ipv4_address, 0))
    error_message = "ipv4_address must be in CIDR notation, e.g. 192.0.2.10/24."
  }
}

variable "ipv4_gateway" {
  description = "IPv4 default gateway."
  type        = string
}

variable "dns_servers" {
  description = "DNS servers for the guest."
  type        = list(string)
}

variable "dns_domain" {
  description = "DNS search domain for the guest (optional)."
  type        = string
  default     = null
}

variable "admin_username" {
  description = "Admin user created by cloud-init (SSH key login only)."
  type        = string
}

variable "ssh_public_keys" {
  description = "SSH public keys authorized for the admin user."
  type        = list(string)

  validation {
    condition     = length(var.ssh_public_keys) > 0
    error_message = "At least one SSH public key is required."
  }
}

variable "start_on_boot" {
  description = "Start the VM when the Proxmox host boots."
  type        = bool
  default     = true
}
