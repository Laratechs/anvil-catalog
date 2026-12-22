# Service orders created from the vintagestory template
# (-option template=vintagestory), a game server.
# tests/run.sh renders it and runs this file with mock providers.

mock_provider "github" {
  mock_resource "github_repository" {
    defaults = { html_url = "https://github.com/Laratechs/orders" }
  }
}

run "apply" {
  assert {
    # The repository is created from the template.
    condition     = module.service_repository.template == "Laratechs/anvil-template-vintagestory"
    error_message = "template: ${module.service_repository.template}"
  }
}
