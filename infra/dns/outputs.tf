output "zone_id" {
  value = aws_route53_zone.primary.zone_id
}

output "domain_name" {
  value = aws_route53_zone.primary.name
}

# Set these four values as the domain's nameservers in the Afrihost panel to
# delegate DNS to Route53. Only needed once, on initial setup.
output "name_servers" {
  value = aws_route53_zone.primary.name_servers
}

# Canonical DNS name for the k3s API server. The A record itself is owned by
# the compute stack (it owns the server and its public IP); the name is
# exported here so other stacks and MAINTENANCE.md can reference one source.
output "k8s_api_fqdn" {
  value = "k8s.${aws_route53_zone.primary.name}"
}
