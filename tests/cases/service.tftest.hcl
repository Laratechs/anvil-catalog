# Service orders with no clouds.
# tests/run.sh renders it and runs this file with mock providers.

mock_provider "github" {
  # With this empty listing, an imported repository would get the missing
  # files, so the added_files assertion below shows that this one is not
  # treated as imported.
  mock_data "github_rest_api" {
    defaults = { code = 200, body = "{\"tree\": []}" }
  }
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
    # Without -option template, the default: Go.
    condition     = module.service_repository.template == "Laratechs/anvil-template-go"
    error_message = "template: ${module.service_repository.template}"
  }
  assert {
    # The service wasn't imported, so Anvil adds no files.
    condition     = length(module.service_repository.added_files) == 0
    error_message = "added files: ${jsonencode(module.service_repository.added_files)}"
  }
  assert {
    condition     = length(local.children_cloud) == 0
    error_message = "children: ${jsonencode(local.children_cloud)}"
  }
}

# A team edits a lint file (.golangci.yml) in the service's repository, and
# the service is applied again. Lint configuration was seeded once, from the
# template, so it is nothing Terraform reads or writes: whatever the file
# now holds, the only file the plan can commit is Anvil's CI settings, and
# the team's edit stays.
run "lint_edited" {
  command = plan

  assert {
    condition     = module.service_repository.managed_files == tolist([".github/anvil-ci.env"])
    error_message = "managed files: ${jsonencode(module.service_repository.managed_files)}"
  }
}
