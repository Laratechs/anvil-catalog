# Service survival with the gcpvm deployment, where settings give every VM
# a DNS name in Cloudflare (tests/dns.json).
# tests/run.sh renders it and runs this file with mock providers.

mock_provider "google" {
  mock_resource "google_service_account" {
    defaults = {
      name  = "projects/shared/serviceAccounts/ci-survival@shared.iam.gserviceaccount.com"
      email = "ci-survival@shared.iam.gserviceaccount.com"
    }
  }
  mock_resource "google_compute_address" {
    defaults = { address = "34.1.2.3" }
  }
}

mock_provider "github" {
  mock_resource "github_repository" {
    defaults = { html_url = "https://github.com/Laratechs/survival" }
  }
}

mock_provider "cloudflare" {
  mock_data "cloudflare_zone" {
    defaults = { zone_id = "0123456789abcdef0123456789abcdef" }
  }
}

run "apply" {
  assert {
    # An unproxied A record for the service's name, pointing at the static
    # address, in the zone the (mocked) lookup found.
    condition = (
      module.cloud_gcpvm_vm.dns_record.zone_id == "0123456789abcdef0123456789abcdef" &&
      module.cloud_gcpvm_vm.dns_record.name == "survival.apps.laratechs.com" &&
      module.cloud_gcpvm_vm.dns_record.type == "A" &&
      module.cloud_gcpvm_vm.dns_record.content == "34.1.2.3" &&
      module.cloud_gcpvm_vm.dns_record.proxied == false &&
      strcontains(module.cloud_gcpvm_vm.dns_record.comment, "Managed by Anvil")
    )
    error_message = "record: ${jsonencode(module.cloud_gcpvm_vm.dns_record)}"
  }
  assert {
    # Players connect to the name, on the first port.
    condition     = output.cloud_gcpvm.address == "survival.apps.laratechs.com:25565"
    error_message = "status: ${jsonencode(output.cloud_gcpvm)}"
  }
}
