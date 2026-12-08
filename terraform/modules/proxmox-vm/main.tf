# A small Linux VM built from a cloud image, configured with Proxmox's built-in
# cloud-init drive. API-only: no snippets and no SSH to the hypervisor.

resource "proxmox_virtual_environment_vm" "this" {
  name        = var.name
  description = var.description
  tags        = var.tags
  node_name   = var.node_name
  vm_id       = var.vm_id
  pool_id     = var.pool_id

  on_boot         = var.start_on_boot
  started         = true
  stop_on_destroy = true

  operating_system {
    type = "l26"
  }

  cpu {
    cores = var.cpu_cores
    type  = var.cpu_type
  }

  memory {
    dedicated = var.memory_mb
  }

  scsi_hardware = "virtio-scsi-single"

  disk {
    datastore_id = var.disk_datastore_id
    interface    = "scsi0"
    import_from  = var.cloud_image_file_id
    size         = var.disk_size_gb
    discard      = "on"
    iothread     = true
    ssd          = true
  }

  network_device {
    bridge   = var.network_bridge
    model    = "virtio"
    firewall = var.network_firewall
  }

  # Debian cloud images log to the serial console.
  serial_device {}

  # qemu-guest-agent is not in the cloud image; Ansible installs it after first boot.
  # The IP is static, so don't block refresh/apply waiting for the agent to report one.
  agent {
    enabled = true
    wait_for_ip {
      disabled = true
    }
  }

  initialization {
    datastore_id = var.cloudinit_datastore_id

    ip_config {
      ipv4 {
        address = var.ipv4_address
        gateway = var.ipv4_gateway
      }
    }

    dns {
      servers = var.dns_servers
      domain  = var.dns_domain
    }

    user_account {
      username = var.admin_username
      keys     = var.ssh_public_keys
    }
  }

  lifecycle {
    # A newer cloud image must not silently rebuild an existing VM.
    ignore_changes = [disk[0].import_from]
  }
}
