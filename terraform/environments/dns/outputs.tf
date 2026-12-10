output "records" {
  description = "Managed DNS records: key => \"FQDN TYPE content\"."
  value       = { for k, r in cloudflare_dns_record.this : k => "${r.name} ${r.type} ${r.content}" }
}
