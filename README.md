# anvil-catalog

What [Anvil](https://github.com/Laratechs/anvil) builds. Anvil is the engine:
it accepts requests, tracks services and their clouds, and runs Terraform.
This repository says what a **service** and each **deployment** (where a
service runs) are made of.

It was Anvil's built-in catalog (`catalog/` in the anvil repository) until
the split in Laratechs/anvil#11, and keeps that history. Tag `v0.1.0` is
the content anvil built in last.

| Path | What it is |
| --- | --- |
| `catalog.hcl` | The catalog contract version, and optionally the anvil and Terraform versions this catalog needs |
| `definitions/service.hcl` | A service: a GitHub repository created from the template the requester chooses (see [Service templates](#service-templates)), with CI that publishes an image and deploys it to the service's clouds |
| `definitions/cloud-gcp.hcl` | `deployment "gcp"`: the platform-managed deployment, a Cloud Run service in a shared project, with its own image repository and service accounts |
| `definitions/cloud-aws.hcl` | `deployment "aws"`: a self-managed deployment, an AWS account in AWS Organizations (off for now: it can't be requested while no aws binding exists) |
| `definitions/deployment-gcpvm.hcl` | `deployment "gcpvm"`: a platform-managed deployment for a server that players reach by address, such as a game server. It is a VM in the shared project that runs the service's container, with a disk that is snapshotted daily, a static IP address, and firewall rules for the ports the requester chooses. When the operator turns DNS on, it also gets a Cloudflare DNS name, `<service>.<dns_domain>`. It can be stopped and started, and keeps its disk, address and name while stopped |
| `definitions/deployment-gcpproject.hcl` | `deployment "gcpproject"`: the self-managed deployment, an empty GCP project of the service's own, created in the folder its binding names |
| `definitions/addon-postgres.hcl` | `addon "postgres"`: a PostgreSQL database for a service on the gcp deployment. A Cloud SQL instance per gcp binding is shared, and each service gets a database owned by its runtime identity, with IAM database authentication and no password |
| `components/*` | The Terraform modules the definitions use, each with an `anvil.json` of progress labels |
| `tests/` | Content tests: rendered services applied with mock providers |

The contract between Anvil and this repository (what a definition may
declare, what Anvil passes it and what it reads back) is Anvil's catalog
contract, version 4 (`contract = 4` in `catalog.hcl`), documented with
Anvil.

## Service templates

A new service's repository is copied from a template repository, which the
requester chooses with the service's `template` option:

```
anvil service create -option template=python orders
```

Without the option a service gets `go`. `anvil catalog show` lists the
templates on offer, and any other value is refused when it is requested.
The template is **fixed once the service has it**, the default included: a
service keeps the template it was created with, and asking for another is
refused. The repository is copied from the template once, so moving a
service to another template isn't offered.

| `template` | Repository | Stack | Checks in CI |
| --- | --- | --- | --- |
| `go` (default) | [`Laratechs/anvil-template-go`](https://github.com/Laratechs/anvil-template-go) | Go `net/http` | `go test -race`, `golangci-lint` with `gosec`, `govulncheck` |
| `python` | [`Laratechs/anvil-template-python`](https://github.com/Laratechs/anvil-template-python) | Python 3.14, FastAPI, uv | `pytest`, `ruff` with its bandit rules, `pip-audit` |
| `rust` | [`Laratechs/anvil-template-rust`](https://github.com/Laratechs/anvil-template-rust) | Rust, axum on tokio | `cargo test`, `clippy -D warnings`, `rustfmt`, `cargo deny` |
| `typescript` | [`Laratechs/anvil-template-typescript`](https://github.com/Laratechs/anvil-template-typescript) | Node.js 26, TypeScript, Fastify | `node --test`, `tsc`, `eslint` with security rules, `prettier`, `npm audit` |
| `minecraft` | [`Laratechs/anvil-template-minecraft`](https://github.com/Laratechs/anvil-template-minecraft) | A Minecraft server, with its modpack and settings as files | Checks the settings files, `shellcheck`, `hadolint` |
| `vintagestory` | [`Laratechs/anvil-template-vintagestory`](https://github.com/Laratechs/anvil-template-vintagestory) | A Vintage Story server, with its mods and settings as files | Checks the settings and mods, `shellcheck`, `hadolint` |

The HTTP templates (`go`, `python`, `rust` and `typescript`) pair with the
`gcp` deployment, and the game servers (`minecraft` and `vintagestory`) pair
with `gcpvm`:

```
anvil service create -option template=minecraft -deploy -deployment=gcpvm survival
anvil service create -option template=vintagestory -deploy -deployment=gcpvm -option ports=42420/tcp,42420/udp homestead
```

A Vintage Story server needs the `ports` option, because `gcpvm` opens only
Minecraft's port by default.

Each HTTP template is a GitHub template repository with the same
contract, so the `gcp` deployment runs any of them:

- a server that listens on `$PORT` (default `8080`), answers `/healthz`,
  stops cleanly on SIGTERM and logs JSON to stdout;
- a `Dockerfile` that takes the `SERVICE_NAME` build argument and runs as
  a non-root user;
- a CI workflow whose `build` job builds, tests, lints and scans the code
  in the template's language and builds the image once, and whose
  `publish`, `push` and `deploy` jobs are the same in every template. Anvil
  copies it into a service once, when the service is created; after that
  it is the team's and Anvil never rewrites it;
- a `service.yaml` that configures the service on Cloud Run, which the
  `deploy` job applies. Only the `go` template has one so far. The others
  still use `.github/runtime-env.yaml` and `.github/runtime-secrets.txt`,
  and their `deploy` jobs differ from its job until they move.

The game server templates have the same `build` and `push` jobs, and no
`deploy` job. The image is a server that keeps its world in `/data`. The VM
runs the newest image each time it starts, so a new image reaches players at
the server's next start.

Anvil copies a template into a service once, when the service is created:
the CI workflow, the lint configuration and everything else. After that
every file is the team's, and a change to a template reaches new services
only. The one file Anvil keeps managing is `.github/anvil-ci.env`, the
Actions variables it hands to CI, which it rewrites when they change.

### Imported repositories

`anvil service import` brings a repository that already exists under Anvil.
Anvil doesn't copy the template's code into it. It commits
`.github/anvil-ci.env`, as for every service, and adds these files if they are
missing:

| File | Added when |
| --- | --- |
| The template's lint configuration, such as `.golangci.yml` | The repository has no file at the same path |
| The template's `.github/workflows/ci.yml` | The repository has no files in `.github/workflows/` |

Anvil adds these files once. After that they belong to the team, and Anvil
doesn't undo a change to them or put back a deleted one. The import preview
lists every file Anvil will add.

Before you import a repository, check that:

- its default branch is `main` and has at least one commit. Otherwise the
  import fails.
- its lint configuration has the same file name as the template's. Anvil
  doesn't recognize other names, so a repository with `.golangci.yaml` also
  gets the template's `.golangci.yml`.

Don't delete `.github/anvil-ci.env`. Anvil commits it last, and uses it to
tell that the missing files were already added. If it is deleted, the next
apply adds missing files again, including any the team removed on purpose.

### Adding a template

1. Create `Laratechs/anvil-template-<name>` as a GitHub template
   repository that meets the contract above, with its default branch
   `main`.
2. In `definitions/service.hcl`, add `<name>` to `choices.template` and
   `<name> = "Laratechs/anvil-template-<name>"` to the `template` map, and
   list the template's lint configuration files in the `lint_files` map.
3. Add `tests/cases/template-<name>.tftest.hcl` and `<name>` to the
   template loop in `tests/run.sh`, add a row above, and release a tag.

Removing one is a breaking change: a service created from it fails its
next apply until the template is offered again, because Anvil keeps the
value a service stores rather than change it.

## How Anvil uses it

Every Anvil server names its catalog, pinned to a tag:

```hcl
catalog {
  source = "git::https://github.com/Laratechs/anvil-catalog.git?ref=v0.5.0"
}
```

The repository is public, so servers fetch it with no credentials. On
every apply Anvil generates a root module with one module
block per component of the service's definitions, and records the catalog
revision on the service. A new tag reaches existing services the next time
each is applied.

Where clouds land (the shared GCP project, the AWS organization) is a
**cloud binding** an operator creates on the server, declared by each
cloud's `binding { }` block. How they are deployed is **settings**
(`settings "cloud_gcp" { public = false }` in the server's configuration).

## Releasing

Tag `main` as `vMAJOR.MINOR.PATCH` once CI and `tests/run.sh` pass, then
point servers at the new tag (and anvil's CI, which tests the tag servers
run). Note changes that alter what an existing service's Terraform plans
in the tag's message. Module addresses are state: renaming a component or a
resource in a module moves or replaces it unless the module adds a `moved`
block. Anvil's upgrade scenario (`TestUpgrade` in its e2e harness) runs a
catalog against services created by an earlier one:

```
ANVIL_E2E_CATALOG=$PWD ANVIL_E2E=1 go test -C ../anvil ./e2e/ -v -run Upgrade -timeout 30m
```

## Testing

This repository's CI runs `terraform fmt -check` and `terraform validate`
on every component.

`tests/run.sh` tests what the definitions build: it renders a service for
each case with `anvil catalog render` and runs `terraform init`,
`validate` and `test` on it, with the case's assertions in
`tests/cases/<case>.tftest.hcl`. The tests use mock providers, so they need
no credentials and create nothing, but they download the real providers.
`tests/bindings.json` holds the bindings the cases render with. It needs
anvil, which is private, so it runs where anvil is: run it before tagging,
with Terraform 1.16 or later and an anvil checkout beside this one,

```
go install -C ../anvil ./cmd/anvil
tests/run.sh          # every case
tests/run.sh gcp      # one case
```

and anvil's CI runs it against the tag servers run on every change to
anvil, and against `main` nightly. Set `requires_anvil` in `catalog.hcl`
when a change needs a newer anvil release.

Anvil's e2e harness also tests this catalog against the real binary,
Terraform and GitHub; it runs the `anvil-catalog` checkout beside anvil by
default.
