# Secrets are never variables here: the Cloudflare token comes from CLOUDFLARE_API_TOKEN and
# the state encryption key from TF_ENCRYPTION (see versions.tf and scripts/tofu).

variable "zone_id" {
  description = "Cloudflare zone ID (dashboard: the domain's Overview page, API section)."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{32}$", var.zone_id))
    error_message = "zone_id must be the 32-character hex zone ID."
  }
}

variable "zone_name" {
  description = "The zone's domain name, e.g. example.com."
  type        = string
}

variable "records" {
  description = <<-EOT
    DNS records to manage, keyed by the name relative to the zone (e.g. "home" for
    home.example.com). Records are DNS-only (not proxied through Cloudflare) unless proxied = true.
  EOT
  type = map(object({
    type    = string
    content = string
    proxied = optional(bool, false)
    ttl     = optional(number, 1) # 1 = automatic
    comment = optional(string)
  }))

  validation {
    condition     = alltrue([for r in values(var.records) : contains(["A", "AAAA", "CNAME", "TXT"], r.type)])
    error_message = "Only A, AAAA, CNAME and TXT records are expected here."
  }
}
