# A GitHub repository for one Anvil service, created from a template
# repository or adopted by "anvil service import". Services have no owning
# team: organization members get access from the org's base permission.

terraform {
  # Terraform 1.16 added destroy = false, which github_repository_file.added
  # uses.
  required_version = ">= 1.16"
  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.0"
    }
  }
}

locals {
  template_owner = split("/", var.template)[0]
  template_name  = split("/", var.template)[1]
}

resource "github_repository" "this" {
  name        = var.name
  description = var.description
  visibility  = var.visibility
  archived    = var.archived

  # Issues are on. Left unset, the provider turns them off for a repository
  # it adopts (anvil service import), whose team may be using them.
  has_issues             = true
  has_wiki               = false
  has_projects           = false
  delete_branch_on_merge = true
  allow_merge_commit     = false
  allow_squash_merge     = true
  allow_rebase_merge     = true

  topics = ["anvil-managed"]

  # The template is copied once, when the repository is created.
  template {
    owner                = local.template_owner
    repository           = local.template_name
    include_all_branches = false
  }

  lifecycle {
    # Deleting a service's repository is never done by an ordinary apply.
    prevent_destroy = true
    # Repositories that predate templates, or whose template changed, are
    # not recreated.
    ignore_changes = [template, auto_init]
  }
}

# Every file in the repository is seeded once, when it is created from the
# template (the CI workflow and the lint configuration), and then belongs to
# the team: Anvil never rewrites it, and a platform change to a template
# reaches new services only. The one file Anvil manages is
# .github/anvil-ci.env, below. An imported repository is not created from the
# template, so github_repository_file.added gives it the files it is missing,
# also once.
#
# Earlier versions committed the lint configuration on every apply, as
# github_repository_file.synced (and before that .managed). A service
# created then has those in its state: they are forgotten without being
# destroyed, so every file stays as it is in the repository. Drop these
# blocks once no service state holds either resource.
removed {
  from = github_repository_file.synced

  lifecycle {
    destroy = false
  }
}

removed {
  from = github_repository_file.managed

  lifecycle {
    destroy = false
  }
}

resource "github_actions_variable" "this" {
  for_each = var.actions_variables

  repository    = github_repository.this.name
  variable_name = each.key
  value         = each.value
}

# These find out which files an imported repository already has. An import's
# preview waits for every call the provider makes, and it makes them one at a
# time, so each of these is a single call: github_tree needs
# github_repository_branches first, and github_repository_file makes three
# calls for each file.
#
# They list the root and .github directories separately because GitHub
# shortens the recursive listing of a large repository. A directory that
# isn't there answers 404, which the data source returns rather than fails on.
#
# If the repository's default branch has another name, nothing is added. The
# import then fails when it commits .github/anvil-ci.env. If the repository is
# empty, GitHub answers 409 and the preview already fails.
data "github_rest_api" "root" {
  count = var.imported ? 1 : 0

  endpoint = "repos/${var.org}/${var.name}/git/trees/${var.default_branch}"
}

data "github_rest_api" "dot_github" {
  count = var.imported ? 1 : 0

  endpoint = "repos/${var.org}/${var.name}/git/trees/${var.default_branch}:.github"
}

locals {
  root_files       = flatten([for r in data.github_rest_api.root : jsondecode(r.body).tree[*].path if r.code == 200])
  dot_github_files = flatten([for r in data.github_rest_api.dot_github : jsondecode(r.body).tree[*].path if r.code == 200])

  # Anvil commits .github/anvil-ci.env last. Once the repository has it, the
  # missing files have been added, and any that is missing now was deleted by
  # the team.
  has_ci_settings = contains(local.dot_github_files, basename(local.ci_settings_path))

  # A .github/workflows directory always holds a file, because Git doesn't
  # store empty directories.
  files_to_add = anytrue([for r in data.github_rest_api.root : r.code == 200]) && !local.has_ci_settings ? concat(
    tolist(setsubtract(var.lint_files, local.root_files)),
    contains(local.dot_github_files, "workflows") ? [] : [".github/workflows/ci.yml"],
  ) : []
}

data "github_rest_api" "template" {
  for_each = toset(local.files_to_add)

  endpoint = "repos/${var.template}/contents/${each.key}"

  lifecycle {
    postcondition {
      condition     = self.code == 200
      error_message = "The template ${var.template} has no ${each.key}, which an imported repository gets from it."
    }
  }
}

# Adds the missing files to an imported repository. On the next apply
# files_to_add is empty, and destroy = false makes Terraform stop tracking
# the files without deleting them. From then on, Anvil leaves the team's
# changes to them alone, deletions included.
resource "github_repository_file" "added" {
  for_each = data.github_rest_api.template

  repository     = github_repository.this.name
  branch         = var.default_branch
  file           = each.key
  content        = base64decode(jsondecode(each.value.body).content)
  commit_message = "Add ${each.key} from ${var.template}"

  lifecycle {
    destroy = false
  }
}

# A copy of the Actions variables, committed after they are set. Variables
# alone don't run CI, so a new service, or one given a cloud, would wait
# for its next merge to publish and deploy. This commit is a push to the
# default branch: CI runs on it with the new variables, and its SHA lets
# the CLI follow that run (status ci_commit).
locals {
  ci_settings_path = ".github/anvil-ci.env"
}

resource "github_repository_file" "ci_settings" {
  # Keyed by path, which progress shows ("committing .github/anvil-ci.env").
  for_each = length(var.actions_variables) > 0 ? toset([local.ci_settings_path]) : toset([])

  repository = github_repository.this.name
  branch     = var.default_branch
  file       = each.key
  content = join("\n", concat([
    "# Managed by Anvil: the Actions variables it sets on this repository.",
    "# It is the one file Anvil keeps managing after the repository is created:",
    "# Anvil rewrites it whenever the variables change, so CI runs (and deploys)",
    "# with them. Edits here are overwritten; the rest of the repository is yours.",
  ], [for k in sort(keys(var.actions_variables)) : "${k}=${var.actions_variables[k]}"], [""]))
  commit_message      = "Update Anvil's CI settings"
  overwrite_on_create = true

  # Commit this file last. The CI run it starts needs the variables, and its
  # presence shows that the missing files were added (has_ci_settings).
  depends_on = [github_actions_variable.this, github_repository_file.added]
}

# The commit that last changed the file. The resource's own commit_sha is
# only set on create, so after an update it names the previous commit (whose
# CI run the new one cancels); reading the file back after the change gets
# the current one.
data "github_repository_file" "ci_settings" {
  for_each = github_repository_file.ci_settings

  repository = github_repository.this.name
  branch     = each.value.branch
  file       = each.value.file

  depends_on = [github_repository_file.ci_settings]
}
