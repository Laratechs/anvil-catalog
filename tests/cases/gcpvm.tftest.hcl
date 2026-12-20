# Service orders with the gcpvm deployment, running.
# tests/run.sh renders it and runs this file with mock providers.

mock_provider "google" {
  mock_resource "google_service_account" {
    defaults = {
      name  = "projects/shared/serviceAccounts/ci-orders@shared.iam.gserviceaccount.com"
      email = "ci-orders@shared.iam.gserviceaccount.com"
    }
  }
  mock_resource "google_compute_address" {
    defaults = { address = "34.1.2.3" }
  }
}

mock_provider "github" {
  mock_resource "github_repository" {
    defaults = { html_url = "https://github.com/Laratechs/orders" }
  }
}

run "apply" {
  assert {
    condition     = length(local.children_cloud) == 1 && local.children_cloud[0].name == "gcpvm" && local.children_cloud[0].type == "platform-managed"
    error_message = "children: ${jsonencode(local.children_cloud)}"
  }
  assert {
    # CI can sign in and push the image. Nothing names a service to deploy
    # to, so the template's deploy job doesn't run. The VM pulls the image
    # when it starts.
    condition = local.children_cloud[0].exports == {
      ANVIL_GCP_PROJECT                    = "shared"
      ANVIL_GCP_REGION                     = "us-central1"
      ANVIL_GCP_IMAGE                      = "us-central1-docker.pkg.dev/shared/orders/orders"
      ANVIL_GCP_SERVICE_ACCOUNT            = "ci-orders@shared.iam.gserviceaccount.com"
      ANVIL_GCP_WORKLOAD_IDENTITY_PROVIDER = "projects/123/locations/global/workloadIdentityPools/github/providers/github"
    }
    error_message = "exports: ${jsonencode(local.children_cloud[0].exports)}"
  }
  assert {
    # Players connect to the static address on the first port.
    condition = (
      output.cloud_gcpvm.kind == "compute_instance" &&
      output.cloud_gcpvm.id != "" &&
      output.cloud_gcpvm.address == "34.1.2.3:25565" &&
      output.cloud_gcpvm.console_url == "https://console.cloud.google.com/compute/instancesDetail/zones/us-central1-a/instances/orders?project=shared"
    )
    error_message = "status: ${jsonencode(output.cloud_gcpvm)}"
  }
  assert {
    # DNS is off by default, so there is no record.
    condition     = module.cloud_gcpvm_vm.dns_record == null
    error_message = "dns: ${jsonencode(module.cloud_gcpvm_vm.dns_record)}"
  }
  assert {
    condition     = module.cloud_gcpvm_vm.vm.desired_status == "RUNNING"
    error_message = "desired_status: ${module.cloud_gcpvm_vm.vm.desired_status}"
  }
  assert {
    # The default opens one port and nothing else.
    condition     = jsonencode(module.cloud_gcpvm_vm.firewall) == jsonencode({ tcp = ["25565"] })
    error_message = "firewall: ${jsonencode(module.cloud_gcpvm_vm.firewall)}"
  }
  assert {
    # At every boot the VM pulls the newest image, retrying until CI has
    # pushed one, and runs it with the disk at /data and the port published.
    condition = alltrue([
      strcontains(module.cloud_gcpvm_vm.cloud_init, "until docker pull us-central1-docker.pkg.dev/shared/orders/orders:latest"),
      strcontains(module.cloud_gcpvm_vm.cloud_init, "-v /mnt/disks/data:/data -p 25565:25565/tcp us-central1-docker.pkg.dev/shared/orders/orders:latest"),
    ])
    error_message = "cloud-init: ${module.cloud_gcpvm_vm.cloud_init}"
  }
}
