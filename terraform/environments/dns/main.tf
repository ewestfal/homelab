locals {
  static_records = { for k, r in var.records : k => r if !r.ddns }
  ddns_records   = { for k, r in var.records : k => r if r.ddns }
}

resource "cloudflare_dns_record" "this" {
  for_each = local.static_records

  zone_id = var.zone_id
  name    = "${coalesce(each.value.name, each.key)}.${var.zone_name}" # FQDN; the provider warns on relative names
  type    = each.value.type
  content = each.value.content
  proxied = each.value.proxied
  ttl     = each.value.ttl
  comment = coalesce(each.value.comment, "Managed by OpenTofu (homelab)")
}

# Records whose content (the address) is kept current by a dynamic DNS updater. OpenTofu still
# owns everything else about them.
resource "cloudflare_dns_record" "ddns" {
  for_each = local.ddns_records

  zone_id = var.zone_id
  name    = "${coalesce(each.value.name, each.key)}.${var.zone_name}"
  type    = each.value.type
  content = each.value.content
  proxied = each.value.proxied
  ttl     = each.value.ttl
  comment = coalesce(each.value.comment, "Managed by OpenTofu (homelab); address updated by DDNS")

  lifecycle {
    ignore_changes = [content]
  }
}
