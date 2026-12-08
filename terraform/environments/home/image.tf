# Debian cloud image, downloaded by Proxmox itself (API-only) and verified against a
# pinned checksum. Pin a dated build, never `latest/`, so the checksum stays valid.
#
# Required privileges: Datastore.AllocateTemplate on the image storage and
# Sys.AccessNetwork on the node (see docs/proxmox-bootstrap.md).
resource "proxmox_download_file" "debian_cloud_image" {
  node_name    = var.proxmox_node
  datastore_id = var.image_datastore_id
  content_type = "import"

  url                = var.cloud_image.url
  file_name          = var.cloud_image.file_name
  checksum           = var.cloud_image.checksum
  checksum_algorithm = var.cloud_image.checksum_algorithm
}
