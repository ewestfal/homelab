# Authentication: the API token is read from the PROXMOX_VE_API_TOKEN environment
# variable (injected by `op run`), so it never appears in configuration, variables or state.
#
# TLS verification stays on. The workstation must trust the Proxmox cluster CA, and the
# endpoint must match a name or IP in the node certificate. See docs/proxmox-bootstrap.md.
provider "proxmox" {
  endpoint = var.proxmox_endpoint
  insecure = false
}
