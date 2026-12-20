# Changelog

## Unreleased

### Breaking

- **Catalog contract 4, which needs Anvil v0.4.0** (Laratechs/anvil#114).
  `catalog.hcl` sets `contract = 4` and `requires_anvil = ">= 0.4.0"`,
  because the gcpvm deployment uses `anvil.stopped` and the `address`
  status key. A server on an older Anvil refuses to start with this
  catalog, so upgrade Anvil first.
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

### Added

- **`deployment "gcpvm"`, a VM that runs the service's container**
  (Laratechs/anvil#115). It is for a server that players reach by address,
  such as a Minecraft server. It is platform-managed and lands in the
  shared project that a gcpvm binding names. The binding takes the same
  values as the gcp binding, plus a `zone`.

  Its `components/gcp-vm` module creates:
  - A Container-Optimized OS VM. Every time it boots, it pulls
    `$ANVIL_GCP_IMAGE:latest` and runs it with its disk at `/data` and the
    chosen ports published. If CI hasn't pushed an image yet, it keeps
    retrying.
  - A persistent disk with a daily snapshot. The `snapshot_retention_days`
    setting (default 14) says how long snapshots are kept, including after
    a force delete.
  - A static IP address, and a firewall rule for each protocol that opens
    exactly the chosen ports on this VM only.
  - An image repository and two service accounts, like the gcp deployment.
    The VM's identity can pull its own images and write logs, and nothing
    else. CI pushes images as the other account, and only workflows in the
    service's repository can use it.

  Requesters choose `ports` (default `25565/tcp`, or several such as
  `25565/tcp,19132/udp`), `machine_type` (default `e2-standard-4`) and
  `disk_size_gb` (default 50).

  The deployment can stop. `anvil service stop` turns the VM off and keeps
  its disk, address and identities, and `anvil service start` runs the
  newest image with the same disk. Its status shows `address`, the static
  IP and the first port, such as `34.1.2.3:25565`. It exports the same CI
  variables as the gcp deployment except `ANVIL_GCP_SERVICE`, so CI never
  deploys to it.
- **The `minecraft` template**, `Laratechs/anvil-template-minecraft`, for
  a Minecraft server on the gcpvm deployment:
  `anvil service create -option template=minecraft -deploy -deployment=gcpvm survival`.
