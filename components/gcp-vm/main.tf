# A VM that runs one Anvil service's container, in a shared project the
# platform team sets up (docs/gcp.md).
#
# This module creates the VM, a persistent disk with daily snapshots, a
# static IP address, firewall rules for the chosen ports, an image
# repository and two service accounts. The service's CI pushes images to the
# repository. The VM pulls the newest image every time it boots, so a new
# image starts running the next time the VM starts. Nothing deploys to a
# running VM.
#
# When dns_zone and dns_domain are set, it also creates a Cloudflare DNS
# record, <service>.<dns_domain>, that points at the static address.

terraform {
  required_version = ">= 1.6"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
    # Reads its API token from CLOUDFLARE_API_TOKEN. While DNS is off it
    # makes no requests, so it needs no token.
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.30"
    }
  }
}

locals {
  # The Workload Identity pool that holds the provider: the provider's name
  # without its /providers/NAME suffix.
  pool = regex("^(projects/[^/]+/locations/global/workloadIdentityPools/[^/]+)/providers/[^/]+$", var.workload_identity_provider)[0]
  # Only workflows in the service's own repository can act as its deployer.
  ci_principal = "principalSet://iam.googleapis.com/${local.pool}/attribute.repository/${var.repository}"
  runtime      = "serviceAccount:${google_service_account.runtime.email}"
  deployer     = "serviceAccount:${google_service_account.deployer.email}"
  labels = {
    managed-by    = "anvil"
    anvil-service = var.service
  }

  registry = "${var.region}-docker.pkg.dev"
  image    = "${local.registry}/${var.project_id}/${google_artifact_registry_repository.this.repository_id}/${var.service}"

  # "25565/tcp,19132/udp" becomes
  # [{ port = "25565", protocol = "tcp" }, { port = "19132", protocol = "udp" }].
  ports = [
    for p in split(",", var.ports) : {
      port     = split("/", trimspace(p))[0]
      protocol = split("/", trimspace(p))[1]
    }
  ]
  # The ports grouped by protocol, one firewall rule each:
  # { tcp = ["25565"], udp = ["19132"] }.
  firewall = {
    for protocol in distinct([for p in local.ports : p.protocol]) :
    protocol => [for p in local.ports : p.port if p.protocol == protocol]
  }

  # The persistent disk as the VM sees it (named after the attached disk's
  # device_name), and where the VM mounts it.
  disk_device = "/dev/disk/by-id/google-data"
  mount_point = "/mnt/disks/data"

  # Whether the VM gets a DNS record. Either setting turns it on, so that
  # setting only one fails the zone lookup's precondition instead of being
  # ignored.
  dns_enabled = var.dns_zone != "" || var.dns_domain != ""
}

# Each service has its own image repository. Artifact Registry grants access
# per repository, so a service's CI can push only its own images, and its VM
# can pull only its own.
resource "google_artifact_registry_repository" "this" {
  project       = var.project_id
  location      = var.region
  repository_id = var.service
  format        = "DOCKER"
  description   = "Images of the ${var.service} service. Managed by Anvil."
  labels        = local.labels
}

# Service account IDs need 6 to 30 characters, and service names have 3 to
# 25, so a 3-character prefix always fits.
resource "google_service_account" "runtime" {
  project      = var.project_id
  account_id   = "vm-${var.service}"
  display_name = "${var.service} runtime"
  description  = "Identity the ${var.service} service's VM runs as. Managed by Anvil."
}

resource "google_service_account" "deployer" {
  project      = var.project_id
  account_id   = "ci-${var.service}"
  display_name = "${var.service} CI"
  description  = "Identity ${var.repository}'s CI pushes images with. Managed by Anvil."
}

# The VM's identity can pull its own images and write logs, and nothing
# else.
resource "google_artifact_registry_repository_iam_member" "runtime_pulls" {
  project    = var.project_id
  location   = var.region
  repository = google_artifact_registry_repository.this.name
  role       = "roles/artifactregistry.reader"
  member     = local.runtime
}

# Container-Optimized OS sends the container's output to Cloud Logging as
# the VM's identity. Google grants log writing for a whole project only.
resource "google_project_iam_member" "runtime_writes_logs" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = local.runtime
}

resource "google_service_account_iam_member" "ci_impersonates_deployer" {
  service_account_id = google_service_account.deployer.name
  role               = "roles/iam.workloadIdentityUser"
  member             = local.ci_principal
}

resource "google_artifact_registry_repository_iam_member" "deployer_pushes" {
  project    = var.project_id
  location   = var.region
  repository = google_artifact_registry_repository.this.name
  role       = "roles/artifactregistry.writer"
  member     = local.deployer
}

# The service's data. The container sees it at /data. It is kept when the VM
# stops and is snapshotted every day.
resource "google_compute_disk" "data" {
  project = var.project_id
  zone    = var.zone
  name    = "${var.service}-data"
  type    = "pd-balanced"
  size    = var.disk_size_gb
  labels  = local.labels
}

resource "google_compute_resource_policy" "snapshots" {
  project     = var.project_id
  region      = var.region
  name        = "${var.service}-snapshots"
  description = "Daily snapshots of the ${var.service} service's disk. Managed by Anvil."

  snapshot_schedule_policy {
    schedule {
      daily_schedule {
        days_in_cycle = 1
        start_time    = "04:00"
      }
    }
    retention_policy {
      max_retention_days = var.snapshot_retention_days
      # When the disk is deleted, its snapshots are still kept for the
      # retention period, so the data can be recovered for that long.
      on_source_disk_delete = "APPLY_RETENTION_POLICY"
    }
    snapshot_properties {
      labels            = local.labels
      storage_locations = [var.region]
    }
  }
}

resource "google_compute_disk_resource_policy_attachment" "snapshots" {
  project = var.project_id
  zone    = var.zone
  disk    = google_compute_disk.data.name
  name    = google_compute_resource_policy.snapshots.name

  lifecycle {
    # A disk can have only one snapshot schedule, and Google won't delete a
    # schedule that is attached to a disk. So when the schedule is replaced
    # (its id changes), detach it first. Changing the retention updates the
    # schedule in place and doesn't trigger this.
    replace_triggered_by = [google_compute_resource_policy.snapshots.id]
  }
}

# The address players connect to. It is kept while the VM is stopped.
resource "google_compute_address" "this" {
  project     = var.project_id
  region      = var.region
  name        = var.service
  description = "Address of the ${var.service} service's VM. Managed by Anvil."
  labels      = local.labels
}

# Finds the Cloudflare zone by name, so operators don't need its ID.
data "cloudflare_zone" "this" {
  count = local.dns_enabled ? 1 : 0

  filter = {
    name = var.dns_zone
  }

  lifecycle {
    precondition {
      condition     = var.dns_zone != "" && (var.dns_domain == var.dns_zone || endswith(var.dns_domain, ".${var.dns_zone}"))
      error_message = "Set both dns_zone and dns_domain, or neither. dns_domain must be the zone or a name inside it, such as apps.laratechs.com in the zone laratechs.com."
    }
  }
}

# The VM's DNS name, such as survival.apps.laratechs.com, pointing at its
# static address. It isn't proxied, because Cloudflare's proxy doesn't carry
# the raw TCP and UDP traffic of game servers. The address stays the same
# while the VM is stopped, and so does the record.
resource "cloudflare_dns_record" "this" {
  count = local.dns_enabled ? 1 : 0

  zone_id = data.cloudflare_zone.this[0].zone_id
  name    = "${var.service}.${var.dns_domain}"
  type    = "A"
  content = google_compute_address.this.address
  # 1 means automatic, which Cloudflare sets to 5 minutes.
  ttl     = 1
  proxied = false
  comment = "Address of the ${var.service} service's VM. Managed by Anvil."
}

# Opens the chosen ports to anyone, on this VM only. The rules target the
# VM's service account, which no other VM runs as. No other port is open.
resource "google_compute_firewall" "ports" {
  for_each = local.firewall

  project                 = var.project_id
  name                    = "anvil-${var.service}-${each.key}"
  network                 = "default"
  description             = "The ${var.service} service's ${upper(each.key)} ports. Managed by Anvil."
  source_ranges           = ["0.0.0.0/0"]
  target_service_accounts = [google_service_account.runtime.email]

  allow {
    protocol = each.key
    ports    = each.value
  }
}

locals {
  # Runs before the container on every boot. It mounts the disk, formatting
  # it only if it has no filesystem yet. Then it pulls the newest image,
  # retrying until one exists, because the VM first boots before CI has
  # pushed anything.
  prepare_script = <<-EOT
    #!/bin/bash
    set -euo pipefail
    # blkid exits with 2 when the disk has no filesystem, which is only true
    # of a new disk. Any other failure must not format it.
    rc=0
    blkid -p ${local.disk_device} >/dev/null || rc=$?
    if [ "$rc" -eq 2 ]; then
      # Owned by uid 1000, the user most images run as.
      mkfs.ext4 -m 0 -E lazy_itable_init=0,lazy_journal_init=0,discard,root_owner=1000:1000 ${local.disk_device}
    fi
    mkdir -p ${local.mount_point}
    mountpoint -q ${local.mount_point} || mount -o discard,defaults ${local.disk_device} ${local.mount_point}
    # Grows the filesystem to fill the disk after disk_size_gb is raised.
    resize2fs ${local.disk_device}
    docker-credential-gcr configure-docker --registries=${local.registry}
    until docker pull ${local.image}:latest; do
      echo "No ${local.image}:latest yet: retrying in 30s."
      sleep 30
    done
    docker rm -f ${var.service} 2>/dev/null || true
  EOT

  # Runs the container, with the disk at /data and the chosen ports
  # published, and restarts it if it exits.
  systemd_unit = <<-EOT
    [Unit]
    Description=The ${var.service} service's container. Managed by Anvil.
    Wants=network-online.target
    After=network-online.target docker.service
    Requires=docker.service

    [Service]
    # Docker reads its registry sign-in settings from $HOME, and root's home
    # directory is read-only on Container-Optimized OS.
    Environment=HOME=/var/lib/anvil
    ExecStartPre=/bin/mkdir -p /var/lib/anvil
    ExecStartPre=/bin/bash /etc/anvil/prepare.sh
    ExecStart=/usr/bin/docker run --rm --name ${var.service} -v ${local.mount_point}:/data ${join(" ", [for p in local.ports : "-p ${p.port}:${p.port}/${p.protocol}"])} ${local.image}:latest
    # Compute Engine gives a stopping VM about 90 seconds to shut down, and
    # the container gets most of it to save its data.
    ExecStop=/usr/bin/docker stop -t 75 ${var.service}
    TimeoutStartSec=infinity
    TimeoutStopSec=85
    Restart=always
    RestartSec=10

    [Install]
    WantedBy=multi-user.target
  EOT

  # Container-Optimized OS doesn't keep /etc across reboots, and it applies
  # cloud-init on every boot, so the files are written and the container
  # started each time.
  cloud_init = "#cloud-config\n${yamlencode({
    write_files = [
      { path = "/etc/anvil/prepare.sh", permissions = "0755", content = local.prepare_script },
      { path = "/etc/systemd/system/anvil-service.service", permissions = "0644", content = local.systemd_unit },
    ]
    runcmd = [
      "systemctl daemon-reload",
      "systemctl start anvil-service.service",
    ]
  })}"
}

resource "google_compute_instance" "this" {
  project      = var.project_id
  zone         = var.zone
  name         = var.service
  machine_type = var.machine_type
  labels       = local.labels
  # Stopping and starting change only this. The VM is turned off or on in
  # place, and its disk, address and identities stay.
  desired_status = var.stopped ? "TERMINATED" : "RUNNING"
  # Lets Terraform stop the VM to change its machine type.
  allow_stopping_for_update = true
  # Anvil's force delete asks for a typed confirmation, which is the
  # protection.
  deletion_protection = false

  boot_disk {
    initialize_params {
      image = "cos-cloud/cos-stable"
      type  = "pd-balanced"
    }
  }

  attached_disk {
    source      = google_compute_disk.data.id
    device_name = "data"
  }

  network_interface {
    network = "default"
    access_config {
      nat_ip = google_compute_address.this.address
    }
  }

  service_account {
    email = google_service_account.runtime.email
    # What the VM can do is limited by its identity's roles, not by scopes.
    scopes = ["cloud-platform"]
  }

  shielded_instance_config {
    enable_secure_boot = true
  }

  metadata = {
    user-data              = local.cloud_init
    google-logging-enabled = "true"
    enable-oslogin         = "TRUE"
  }

  lifecycle {
    # Container-Optimized OS updates itself. A newer image in the family
    # must not replace the VM.
    ignore_changes = [boot_disk[0].initialize_params[0].image]
  }
}
