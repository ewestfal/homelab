resource "cloudflare_dns_record" "this" {
  for_each = var.records

  zone_id = var.zone_id
  name    = "${coalesce(each.value.name, each.key)}.${var.zone_name}" # FQDN; the provider warns on relative names
  type    = each.value.type
  content = each.value.content
  proxied = each.value.proxied
  ttl     = each.value.ttl
  comment = coalesce(each.value.comment, "Managed by OpenTofu (homelab)")
}
