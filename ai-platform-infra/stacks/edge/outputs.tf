output "endpoint_host_name" {
  description = "Front Door endpoint; CNAME the custom domain to it."
  value       = module.edge.endpoint_host_name
}

output "custom_domain_validation_token" {
  description = "TXT record value proving domain ownership."
  value       = module.edge.custom_domain_validation_token
}
