output "records" {
  description = "Managed DNS records: FQDN => content."
  value       = { for k, r in cloudflare_dns_record.this : r.name => r.content }
}
