# Service orders made from a repository that already exists
# ("anvil service import"): the root has an import block for the
# repository, which Terraform adopts instead of creating it.
# tests/run.sh renders it with -import and runs this file with mock
# providers. Each run sets the files the repository has by overriding the
# directory listings the component reads. Runs with the same state_key apply
# the same service again.

mock_provider "github" {
  # What isn't overridden is a file of the template: "from the template\n".
  mock_data "github_rest_api" {
    defaults = { code = 200, body = "{\"content\": \"ZnJvbSB0aGUgdGVtcGxhdGUK\\n\"}" }
  }
}

# Mock providers can't import, so the imported repository is overridden:
# the import block still has to name a resource of the module.
override_resource {
  target = module.service_repository.github_repository.this
  values = { html_url = "https://github.com/Laratechs/orders", full_name = "Laratechs/orders" }
}

# A repository without a workflow or lint configuration gets both.
run "no_files" {
  state_key = "no_files"

  override_data {
    target = module.service_repository.data.github_rest_api.root
    values = { code = 200, body = "{\"tree\": []}" }
  }
  override_data {
    target = module.service_repository.data.github_rest_api.dot_github
    values = { code = 404, body = "{}" }
  }

  assert {
    condition     = output.service.repository_url == "https://github.com/Laratechs/orders" && output.service.image == "ghcr.io/laratechs/orders"
    error_message = "service status: ${jsonencode(output.service)}"
  }
  assert {
    # The service still records its template, though its code isn't copied.
    condition     = module.service_repository.template == "Laratechs/anvil-template-go"
    error_message = "template: ${module.service_repository.template}"
  }
  assert {
    condition     = module.service_repository.added_files == tolist([".github/workflows/ci.yml", ".golangci.yml"])
    error_message = "added files: ${jsonencode(module.service_repository.added_files)}"
  }
  assert {
    condition     = module.service_repository.managed_files == tolist([".github/anvil-ci.env"])
    error_message = "managed files: ${jsonencode(module.service_repository.managed_files)}"
  }
}

# The team deleted both files. The next apply doesn't add them again.
run "added_files_deleted" {
  state_key = "no_files"

  override_data {
    target = module.service_repository.data.github_rest_api.root
    values = { code = 200, body = "{\"tree\": [{\"path\": \".github\"}]}" }
  }
  override_data {
    target = module.service_repository.data.github_rest_api.dot_github
    values = { code = 200, body = "{\"tree\": [{\"path\": \"anvil-ci.env\"}]}" }
  }

  assert {
    condition     = length(module.service_repository.added_files) == 0
    error_message = "added files: ${jsonencode(module.service_repository.added_files)}"
  }
}

# A repository with a workflow and lint configuration gets neither.
run "own_workflow_and_lint" {
  state_key = "own_workflow_and_lint"

  override_data {
    target = module.service_repository.data.github_rest_api.root
    values = { code = 200, body = "{\"tree\": [{\"path\": \".github\"}, {\"path\": \".golangci.yml\"}]}" }
  }
  override_data {
    target = module.service_repository.data.github_rest_api.dot_github
    values = { code = 200, body = "{\"tree\": [{\"path\": \"workflows\"}]}" }
  }

  assert {
    condition     = length(module.service_repository.added_files) == 0
    error_message = "added files: ${jsonencode(module.service_repository.added_files)}"
  }
}

# A repository with only a workflow gets the lint configuration.
run "own_workflow" {
  state_key = "own_workflow"

  override_data {
    target = module.service_repository.data.github_rest_api.root
    values = { code = 200, body = "{\"tree\": [{\"path\": \".github\"}]}" }
  }
  override_data {
    target = module.service_repository.data.github_rest_api.dot_github
    values = { code = 200, body = "{\"tree\": [{\"path\": \"workflows\"}]}" }
  }

  assert {
    condition     = module.service_repository.added_files == tolist([".golangci.yml"])
    error_message = "added files: ${jsonencode(module.service_repository.added_files)}"
  }
}

# A repository without a main branch has nothing to read, and gets nothing.
run "no_main_branch" {
  state_key = "no_main_branch"

  override_data {
    target = module.service_repository.data.github_rest_api.root
    values = { code = 404, body = "{}" }
  }
  override_data {
    target = module.service_repository.data.github_rest_api.dot_github
    values = { code = 404, body = "{}" }
  }

  assert {
    condition     = length(module.service_repository.added_files) == 0
    error_message = "added files: ${jsonencode(module.service_repository.added_files)}"
  }
}
