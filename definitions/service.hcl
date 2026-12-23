# A service: a GitHub repository created from a template repository, with CI
# that publishes an image and deploys it to the service's clouds.
service {
  title = "Service"

  settings {
    # Container registry namespace CI publishes to.
    registry = optional(string, "ghcr.io/laratechs")
    visibility = optional(string, "private")
  }

  options {
    # The template the service's repository is created from (README.md,
    # "Service templates"). It is fixed: the repository is copied from it
    # once, so a service keeps the one it was created with, the default
    # included.
    template = optional(string, "go")
  }
  choices = {
    template = ["go", "python", "rust", "typescript", "minecraft", "vintagestory"]
  }
  immutable = ["template"]
  descriptions = {
    template = "The app or game server your repository starts from."
  }
  # A game server needs a VM that players connect to by address, and the
  # ports its game listens on. The other templates take the catalog's
  # default_deployment.
  implies = {
    template = {
      minecraft = { deployment = "gcpvm" }
      vintagestory = {
        deployment = "gcpvm"
        options    = { ports = "42420/tcp,42420/udp" }
      }
    }
  }

  provider "github" {
    source = "integrations/github"
    config = {
      owner = anvil.org
    }
  }

  component "repository" {
    module = "../components/github-repository"
    inputs = {
      name         = anvil.name
      org          = anvil.org
      description  = anvil.description != "" ? anvil.description : "${anvil.name} service. Created by Anvil."
      visibility   = settings.visibility
      archived     = anvil.lifecycle == "archived"
      template = {
        go           = "Laratechs/anvil-template-go"
        python       = "Laratechs/anvil-template-python"
        rust         = "Laratechs/anvil-template-rust"
        typescript   = "Laratechs/anvil-template-typescript"
        minecraft    = "Laratechs/anvil-template-minecraft"
        vintagestory = "Laratechs/anvil-template-vintagestory"
      }[options.template]
      imported = anvil.imported
      # The lint configuration files at the root of each template. An
      # imported repository gets the ones it doesn't have.
      lint_files = {
        go           = [".golangci.yml"]
        python       = ["ruff.toml"]
        rust         = ["rustfmt.toml", "deny.toml"]
        typescript   = ["eslint.config.js", ".prettierrc.json"]
        minecraft    = []
        vintagestory = []
      }[options.template]
      actions_variables = merge(
        { ANVIL_IMAGE = lower("${settings.registry}/${anvil.name}") },
        children.deployment[*].exports...
      )
    }
  }

  # "anvil service import" adopts the repository that already has the
  # service's name, instead of creating one from the template. Anvil adds
  # the lint configuration and CI workflow the repository doesn't have, once,
  # and commits .github/anvil-ci.env (README.md, "Imported repositories").
  import {
    to = "repository.github_repository.this"
    id = anvil.name
  }

  status {
    repository_url = component.repository.repository_url
    image          = lower("${settings.registry}/${anvil.name}")
    # CI's run on this commit publishes, and deploys to any cloud, with the
    # variables above; the CLI waits for it.
    ci_commit = component.repository.ci_commit
  }

  lifecycle {
    # An archived repository is read-only: only the repository itself is
    # applied, so file changes are not attempted.
    archive_targets = ["repository.github_repository.this"]
    # A force delete forgets everything else (it goes with the repository)
    # and destroys the repository.
    destroy_on_delete = ["repository.github_repository.this"]
  }
}
