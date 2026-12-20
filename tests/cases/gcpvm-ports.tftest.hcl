# Service orders with the gcpvm deployment and two ports
# (-option ports=25565/tcp,19132/udp), like a server that takes both Java
# and Bedrock players.
# tests/run.sh renders it and runs this file with mock providers.

mock_provider "google" {
  mock_resource "google_service_account" {
    defaults = {
      name  = "projects/shared/serviceAccounts/vm-orders@shared.iam.gserviceaccount.com"
      email = "vm-orders@shared.iam.gserviceaccount.com"
    }
  }
}

mock_provider "github" {
  mock_resource "github_repository" {
    defaults = { html_url = "https://github.com/Laratechs/orders" }
  }
}

run "apply" {
  assert {
    # Each protocol gets its own rule, with exactly the chosen ports.
    condition     = jsonencode(module.cloud_gcpvm_vm.firewall) == jsonencode({ tcp = ["25565"], udp = ["19132"] })
    error_message = "firewall: ${jsonencode(module.cloud_gcpvm_vm.firewall)}"
  }
  assert {
    condition     = strcontains(module.cloud_gcpvm_vm.cloud_init, "-p 25565:25565/tcp -p 19132:19132/udp ")
    error_message = "cloud-init: ${module.cloud_gcpvm_vm.cloud_init}"
  }
}
