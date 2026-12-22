# Service orders with the gcp cloud.
# tests/run.sh renders it and runs this file with mock providers.

mock_provider "google" {
  mock_resource "google_service_account" {
    # Known while planning, so next_apply_keeps_the_spec can compare the
    # identity. That takes a value for every computed attribute.
    defaults = {
      id        = "projects/shared/serviceAccounts/ci-orders@shared.iam.gserviceaccount.com"
      name      = "projects/shared/serviceAccounts/ci-orders@shared.iam.gserviceaccount.com"
      email     = "ci-orders@shared.iam.gserviceaccount.com"
      member    = "serviceAccount:ci-orders@shared.iam.gserviceaccount.com"
      unique_id = "1"
    }
    override_during = plan
  }
}

mock_provider "github" {
  mock_data "github_repository_file" {
    defaults = { content = "# kept in sync\n.golangci.yml\n" }
  }
  mock_resource "github_repository" {
    defaults = { html_url = "https://github.com/Laratechs/orders" }
  }
}

run "apply" {
  assert {
    condition     = output.service.image == "ghcr.io/laratechs/orders" && output.service.repository_url == "https://github.com/Laratechs/orders"
    error_message = "service status: ${jsonencode(output.service)}"
  }
  assert {
    # CI's settings are committed after its variables, so the CLI can follow
    # the run that uses them.
    condition     = output.service.ci_commit != ""
    error_message = "ci_commit: ${output.service.ci_commit}"
  }
  assert {
    condition     = length(local.children_cloud) == 1
    error_message = "children: ${jsonencode(local.children_cloud)}"
  }
  assert {
    condition     = output.cloud_gcp.provider == "gcp" && output.cloud_gcp.id != ""
    error_message = "gcp status: ${jsonencode(output.cloud_gcp)}"
  }
  assert {
    # CI gets what it needs to push to the service's own image repository
    # and deploy its Cloud Run service.
    condition = alltrue([
      local.cloud_gcp_exports.ANVIL_GCP_IMAGE == "us-central1-docker.pkg.dev/shared/orders/orders",
      local.cloud_gcp_exports.ANVIL_GCP_SERVICE == "orders",
      local.cloud_gcp_exports.ANVIL_GCP_SERVICE_ACCOUNT != "",
      startswith(local.cloud_gcp_exports.ANVIL_GCP_WORKLOAD_IDENTITY_PROVIDER, "projects/123/"),
    ])
    error_message = "gcp exports: ${jsonencode(local.cloud_gcp_exports)}"
  }
  assert {
    # The runtime identity reads the service's own secrets (<service>-*),
    # and only those, as accessor.
    condition = alltrue([
      module.cloud_gcp_run.runtime_secrets.role == "roles/secretmanager.secretAccessor",
      endswith(module.cloud_gcp_run.runtime_secrets.expression, "/secrets/orders-\")"),
      startswith(module.cloud_gcp_run.runtime_secrets.expression, "resource.name.startsWith(\"projects/"),
    ])
    error_message = "runtime secrets: ${jsonencode(module.cloud_gcp_run.runtime_secrets)}"
  }
  assert {
    condition     = output.cloud_gcp.public == true
    error_message = "gcp public: ${jsonencode(output.cloud_gcp)}"
  }
}

# An apply after a team's deploy changes nothing the team configured
# (Laratechs/anvil#43). A mock provider can't report a change made outside
# Terraform, so the first run writes the deployed service to a state, and the
# second plans the component against that state. tests/run.sh links this
# repository into the test directory as ./catalog.
run "team_deploys" {
  state_key = "spec"
  module {
    source = "./catalog/tests/deployed-cloud-run"
  }
}

run "next_apply_keeps_the_spec" {
  command   = plan
  state_key = "spec"
  module {
    source = "./catalog/components/gcp-cloud-run"
  }
  variables {
    service                    = "orders"
    repository                 = "Laratechs/orders"
    project_id                 = "shared"
    region                     = "us-central1"
    workload_identity_provider = "projects/123/locations/global/workloadIdentityPools/github/providers/github"
  }

  # The whole object, so a field missing from ignore_changes fails here.
  assert {
    condition     = google_cloud_run_v2_service.this == run.team_deploys.service
    error_message = "the plan changes the team's service:\n${jsonencode(google_cloud_run_v2_service.this)}\nfrom\n${jsonencode(run.team_deploys.service)}"
  }
}
