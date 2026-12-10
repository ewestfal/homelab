output "records" {
  description = "Managed DNS records: key => \"FQDN TYPE content\"."
  value       = { for k, r in merge(cloudflare_dns_record.this, cloudflare_dns_record.ddns) : k => "${r.name} ${r.type} ${r.content}" }
}
