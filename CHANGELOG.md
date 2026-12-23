# Changelog

## Unreleased

### Breaking

- **Catalog contract 5, which needs Anvil v0.5.0.** `catalog.hcl` sets
  `contract = 5` and `requires_anvil = ">= 0.5.0"`. A server on an older
  Anvil refuses to start with this catalog, so upgrade Anvil first.
  Existing services plan no change.

### Added

- **`-deploy` works without `-deployment`.** `anvil service create -deploy NAME`
  and `anvil service deploy NAME` get `gcp`, the new `default_deployment`,
  unless the template implies another.
- **The game templates choose their deployment.** A `minecraft` or
  `vintagestory` service gets `gcpvm`, and a `vintagestory` one opens
  `42420/tcp,42420/udp`, without `-deployment` or `-option ports`. What the
  requester names or sets still wins.
- **One line about every option** a requester can set: the service's
  `template`, the `gcp` deployment's `public`, and the `gcpvm` deployment's
  `ports`, `machine_type` and `disk_size_gb`. `GET /v1/catalog` returns them.

### Changed

- **An import's preview is faster.** The `github-repository` component finds
  out which files an imported repository is missing, and reads them from the
  template, with one call to GitHub each instead of up to three. The provider
  makes its calls one at a time, so a preview that adds two files now waits for
  6 instead of 10. What an import adds is unchanged, and existing services plan
  no change.
- An import of an empty repository now fails in the preview instead of the
  apply.
- **A Cloud Run service's images no longer count as data**
  (Laratechs/anvil#106). The `gcp` deployment doesn't declare its image
  repository `stateful` any more, because CI can build the images again. Anvil
  releases after v0.4.1 require an admin's approval before a developer
  archives or undeploys a deployment that holds data. This keeps Cloud Run
  services out of that rule. The images are still deleted as before, but:
  - Anvil no longer lists the image repository as lost data before an archive,
    undeploy or delete.
  - `anvil service migrate` no longer needs `-allow-replace` when a migration
    replaces the image repository. Run CI afterwards to publish an image again.

  Existing services plan no change. The `gcpvm` and `gcpproject` deployments
  still count as holding data.

## v0.7.0 (2026-12-22)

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
- **Terraform 1.16 or later is required** (Laratechs/anvil#120).
  `catalog.hcl` sets `terraform_version = ">= 1.16"`, because the
  `github-repository` component uses `destroy = false`, which Terraform 1.16
  added. A server with an older Terraform refuses to start with this catalog,
  so upgrade Terraform first.
- The `github-repository` component drops its `template_ref` input and adds
  a `managed_files` output, the files it commits on every apply.
- **Teams own their Cloud Run configuration** (Laratechs/anvil#43). The
  `gcp-cloud-run` component creates the Cloud Run service and no longer
  resets how it runs: resources, scaling, concurrency, timeout, probes,
  volumes, networking, traffic and every other setting a team can deploy.
  Anvil still manages the service's name, the identity it runs as, whether
  it is public, its ingress, and the `managed-by` and `anvil-service`
  labels.
  - Existing services need no migration. Settings changed outside Anvil,
    which the next apply used to reset, now stay.
  - New services from the `go`, `python`, `rust` and `typescript` templates
    configure Cloud Run in a `service.yaml`, which replaces
    `.github/runtime-env.yaml` and `.github/runtime-secrets.txt`. An existing
    service keeps its own CI workflow, which still reads those two files.

### Added

- **An imported repository gets the files it is missing**
  (Laratechs/anvil#120). `anvil service import` adds the template's lint
  configuration if the repository has no file at the same path, and the
  template's CI workflow if the repository has no workflow. Anvil adds each
  file once, and then it belongs to the team. See "Imported repositories" in
  the README.
  - A repository that already has `.github/anvil-ci.env`, such as one
    imported with an earlier catalog, gets no files.
  - Until the service's next apply, `anvil service plan` lists the added
    files, because that apply makes Terraform stop tracking them. The files
    stay in the repository.
  - The `github-repository` component has two new inputs, `imported` and
    `lint_files`, and a new output, `added_files`.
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
- **A DNS name for every gcpvm deployment** (Laratechs/anvil#112). Two new
  gcpvm settings give each service's VM a Cloudflare `A` record,
  `<service>.<dns_domain>`, pointing at its static IP:
  - `dns_zone`: the name of the Cloudflare zone, such as `laratechs.com`.
  - `dns_domain`: the domain names go under, such as `apps.laratechs.com`,
    which gives names like `survival.apps.laratechs.com`. It must be the
    zone or a name inside it.

  Both default to `""`, which creates no record and changes nothing. Set
  both or neither: setting only one, or a `dns_domain` outside the zone,
  fails the service's plan.

  Anvil creates the record with the deployment, keeps it while the VM is
  stopped, and deletes it when the deployment is removed or the service is
  force deleted. The record isn't proxied, because Cloudflare's proxy
  doesn't carry game traffic, and its comment says Anvil manages it. The
  service's `address` shows the name instead of the IP, such as
  `survival.apps.laratechs.com:25565`.

  The deployment now declares the `cloudflare/cloudflare` provider
  (`~> 5.30`), so every gcpvm service downloads it. It reads
  `CLOUDFLARE_API_TOKEN` from the server's environment, and the token needs
  Zone Read and DNS Edit permissions on the zone. With DNS off it makes no
  requests and needs no token.
- The `gcp-vm` component takes `dns_zone` and `dns_domain` inputs and has a
  new `dns_record` output.
- **The `minecraft` template**, `Laratechs/anvil-template-minecraft`, for
  a Minecraft server on the gcpvm deployment:
  `anvil service create -option template=minecraft -deploy -deployment=gcpvm survival`.
- **The `vintagestory` template**, `Laratechs/anvil-template-vintagestory`,
  for a Vintage Story server on the gcpvm deployment. It listens on port
  42420 over TCP and UDP, so set those ports when you create it:
  `anvil service create -option template=vintagestory -deploy -deployment=gcpvm -option ports=42420/tcp,42420/udp homestead`.
