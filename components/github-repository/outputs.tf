output "repository_url" {
  value = github_repository.this.html_url
}

output "full_name" {
  value = github_repository.this.full_name
}

output "ci_commit" {
  description = "The commit that last changed .github/anvil-ci.env: CI's run on it uses the current Actions variables. Empty without variables."
  value       = try(data.github_repository_file.ci_settings[local.ci_settings_path].commit_sha, "")
}

output "template" {
  description = "The template repository the service was created from, as owner/name."
  value       = var.template
}

output "managed_files" {
  description = "The files Anvil commits on every apply. Every other file is seeded once, from the template, and then belongs to the team."
  value       = sort(keys(github_repository_file.ci_settings))
}

output "added_files" {
  description = "The files added to an imported repository by this apply. Empty on later applies, and for a repository that was not imported."
  value       = sort(keys(github_repository_file.added))
}
