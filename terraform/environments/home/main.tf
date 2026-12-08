module "reverse_proxy" {
  source = "../../modules/proxmox-vm"

  name        = var.reverse_proxy.name
  description = "nginx reverse proxy. Managed by OpenTofu (homelab repo)."
  tags        = ["opentofu", "reverse-proxy"]

  node_name = var.proxmox_node
  vm_id     = var.reverse_proxy.vm_id
  pool_id   = var.iac_pool_id

  cpu_cores    = var.reverse_proxy.cpu_cores
  memory_mb    = var.reverse_proxy.memory_mb
  disk_size_gb = var.reverse_proxy.disk_size_gb

  disk_datastore_id      = var.vm_datastore_id
  cloudinit_datastore_id = var.vm_datastore_id
  cloud_image_file_id    = proxmox_download_file.debian_cloud_image.id

  network_bridge = var.network_bridge
  ipv4_address   = var.reverse_proxy.ipv4_address
  ipv4_gateway   = var.ipv4_gateway
  dns_servers    = var.dns_servers

  admin_username  = var.admin_username
  ssh_public_keys = var.ssh_public_keys
}
