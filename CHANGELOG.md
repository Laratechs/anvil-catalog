# Changelog

## Unreleased

### Breaking

- **Lint configuration is seeded once** (Laratechs/anvil#79). A service's
  repository gets its lint configuration from the template when it is
  created, like the CI workflow, and Anvil never rewrites it: a team's
  edits survive a re-apply, and a lint change in a template reaches new
  services only. `.github/anvil-ci.env` is the one file Anvil keeps
  managing, and its header now says so.
  - An existing service's next apply forgets the lint files it tracked
    (`github_repository_file.synced`, and any `.managed` left from before)
    without deleting or changing them, and rewrites `.github/anvil-ci.env`
    once for the new header, which starts a CI run.
  - The service setting `template_ref` is gone: nothing is read from a
    template after a service is created. A server that still sets it is
    refused ("not a setting it declares") until it is removed.
  - Templates no longer need `.github/anvil-managed.txt`; Anvil ignores it.
- The `github-repository` component drops its `template_ref` input and adds
  a `managed_files` output, the files it commits on every apply.
