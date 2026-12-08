output "reverse_proxy" {
  description = "Reverse proxy VM identity and address (for the Ansible inventory)."
  value = {
    vm_id        = module.reverse_proxy.vm_id
    name         = module.reverse_proxy.name
    ipv4_address = module.reverse_proxy.ipv4_address
  }
}
