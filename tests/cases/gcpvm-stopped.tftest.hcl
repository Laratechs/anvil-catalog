# Service orders with the gcpvm deployment, stopped ("anvil service stop
# orders"). tests/run.sh renders it and runs this file with mock providers.
# The run sets anvil.stopped itself, as Anvil does. Mock providers can't
# show replacement, so they don't check that a stop changes the VM in place.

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

run "stop" {
  variables {
    anvil = { name = "orders", description = "", lifecycle = "active", org = "Laratechs", imported = false, stopped = true }
  }
  assert {
    condition     = module.cloud_gcpvm_vm.vm.desired_status == "TERMINATED"
    error_message = "desired_status: ${module.cloud_gcpvm_vm.vm.desired_status}"
  }
}
