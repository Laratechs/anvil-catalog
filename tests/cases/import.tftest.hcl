# Service orders made from a repository that already exists
# ("anvil service import"): the root has an import block for the
# repository, which Terraform adopts instead of creating it.
# tests/run.sh renders it with -import and runs this file with mock providers.

mock_provider "github" {
  mock_data "github_repository_file" {
    defaults = { content = "# kept in sync\n.golangci.yml\n" }
  }
  mock_resource "github_repository" {
    defaults = { html_url = "https://github.com/Laratechs/orders" }
  }
}

run "apply" {
  # Mock providers can't import, so the imported repository is overridden:
  # the import block still has to name a resource of the module.
  override_resource {
    target = module.service_repository.github_repository.this
    values = { html_url = "https://github.com/Laratechs/orders", full_name = "Laratechs/orders" }
  }

  assert {
    condition     = output.service.repository_url == "https://github.com/Laratechs/orders" && output.service.image == "ghcr.io/laratechs/orders"
    error_message = "service status: ${jsonencode(output.service)}"
  }
  assert {
    # The service still records its template, though nothing is copied from it.
    condition     = module.service_repository.template == "Laratechs/anvil-template-go"
    error_message = "template: ${module.service_repository.template}"
  }
  assert {
    # An adopted repository's own files, its lint configuration included,
    # are left as they are: Anvil commits only its CI settings.
    condition     = module.service_repository.managed_files == tolist([".github/anvil-ci.env"])
    error_message = "managed files: ${jsonencode(module.service_repository.managed_files)}"
  }
}
