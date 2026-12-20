output "vm" {
  description = "The VM, for Anvil's status. address is where players connect, on the first port: the DNS name, such as survival.apps.laratechs.com:25565, or the static IP when DNS is off, such as 34.1.2.3:25565."
  value = {
    id             = google_compute_instance.this.id
    console_url    = "https://console.cloud.google.com/compute/instancesDetail/zones/${var.zone}/instances/${google_compute_instance.this.name}?project=${var.project_id}"
    address        = "${local.dns_enabled ? cloudflare_dns_record.this[0].name : google_compute_address.this.address}:${local.ports[0].port}"
    desired_status = google_compute_instance.this.desired_status
  }
}

output "ci" {
  description = "What the service's CI needs to push images. There is nothing for CI to deploy, because the VM pulls the newest image when it starts."
  value = {
    project                    = var.project_id
    region                     = var.region
    image                      = local.image
    service_account            = google_service_account.deployer.email
    workload_identity_provider = var.workload_identity_provider
  }
}

output "firewall" {
  description = "The ports open to the VM, grouped by protocol, such as { tcp = [\"25565\"] }."
  value       = local.firewall
}

output "cloud_init" {
  description = "The cloud-init configuration the VM applies at every boot."
  value       = local.cloud_init
}

output "dns_record" {
  description = "The VM's Cloudflare DNS record, as { zone_id, name, type, content, proxied, comment }, or null when DNS is off."
  value = local.dns_enabled ? {
    zone_id = cloudflare_dns_record.this[0].zone_id
    name    = cloudflare_dns_record.this[0].name
    type    = cloudflare_dns_record.this[0].type
    content = cloudflare_dns_record.this[0].content
    proxied = cloudflare_dns_record.this[0].proxied
    comment = cloudflare_dns_record.this[0].comment
  } : null
}
