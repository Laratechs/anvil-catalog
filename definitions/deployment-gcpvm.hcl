# A VM that runs the service's container, in the shared project the
# platform team sets up (docs/gcp.md). It is for servers that players
# connect to by address rather than by URL, such as a game server.
#
# Anvil creates the VM, a persistent disk that is snapshotted every day, a
# static IP address, firewall rules for the chosen ports, an image
# repository and two service accounts. The service's CI pushes images, and
# the VM pulls the newest one every time it boots.
#
# When the operator sets dns_zone and dns_domain, Anvil also creates a
# Cloudflare DNS record, <service>.<dns_domain>, that points at the static
# address. The service's address then shows the name instead of the IP.
#
# The deployment can be stopped with "anvil service stop NAME", which turns
# the VM off and keeps its disk, address and identities. "anvil service
# start NAME" turns it back on and runs the newest image with the same disk.
deployment "gcpvm" {
  type  = "platform-managed"
  title = "VM running the service's container"

  # Where VMs are created. A gcpvm binding names the shared project, like the
  # gcp binding does:
  # anvil binding create -deployment=gcpvm -set project_id=... NAME
  binding {
    # The shared project VMs run in.
    project_id = string
    # The region of the image repositories, static addresses and snapshots.
    region = optional(string, "us-central1")
    # The zone of the VMs and their disks. It must be in the region.
    zone = optional(string, "us-central1-a")
    # The Workload Identity Federation provider GitHub Actions signs in with,
    # as projects/NUMBER/locations/global/workloadIdentityPools/POOL/providers/PROVIDER.
    # It must map attribute.repository = assertion.repository.
    workload_identity_provider = string
  }

  # How every service's VM is set up.
  settings {
    # How many days each daily snapshot of a VM's disk is kept. After a
    # force delete, the disk's snapshots are kept for this long too.
    snapshot_retention_days = optional(number, 14)

    # dns_zone and dns_domain give every VM a DNS name in Cloudflare,
    # <service>.<dns_domain>, such as survival.apps.laratechs.com. Set both,
    # or neither for no names, which is the default.
    #
    # Anvil creates the record with the deployment, keeps it while the VM
    # is stopped, and deletes it when the deployment is removed or the
    # service is force deleted. The record points at the static IP and
    # isn't proxied, so game traffic reaches the VM directly. Service names
    # are unique, so two services never get the same name.
    #
    # Anvil signs in to Cloudflare with CLOUDFLARE_API_TOKEN from the
    # server's environment. The token needs Zone Read and DNS Edit
    # permissions on the zone. With DNS off, no token is needed.
    #
    # The name of the Cloudflare zone, such as laratechs.com.
    dns_zone = optional(string, "")
    # The domain names go under, such as apps.laratechs.com. It must be the
    # zone or a name inside it.
    dns_domain = optional(string, "")
  }

  # What a requester chooses for their own service, such as
  # anvil service create -option ports=25565/tcp,19132/udp ...
  options {
    # The ports the container publishes and the firewall opens, as
    # PORT/PROTOCOL separated by commas. No other port is open. The first is
    # the one the service's address shows.
    ports = optional(string, "25565/tcp")
    # 4 vCPUs and 16 GB of memory, enough for a small modded game server.
    machine_type = optional(string, "e2-standard-4")
    disk_size_gb = optional(number, 50)
  }
  descriptions = {
    ports        = "The only ports open to players, such as 25565/tcp,19132/udp."
    machine_type = "How much CPU and memory your server gets, such as e2-standard-8."
    disk_size_gb = "The size of your server's /data disk in GB, which can grow but never shrink."
  }

  provider "google" {
    source = "hashicorp/google"
    config = {
      project = binding.project_id
      region  = binding.region
    }
  }

  # Creates the DNS record. It reads its token from the server's
  # environment and makes no requests while DNS is off, so it needs no
  # config.
  provider "cloudflare" {
    source  = "cloudflare/cloudflare"
    version = "~> 5.30"
  }

  component "vm" {
    module = "../components/gcp-vm"
    inputs = {
      service                    = anvil.name
      repository                 = "${anvil.org}/${anvil.name}"
      project_id                 = binding.project_id
      region                     = binding.region
      zone                       = binding.zone
      workload_identity_provider = binding.workload_identity_provider
      ports                      = options.ports
      machine_type               = options.machine_type
      disk_size_gb               = options.disk_size_gb
      snapshot_retention_days    = settings.snapshot_retention_days
      dns_zone                   = settings.dns_zone
      dns_domain                 = settings.dns_domain
      # Using anvil.stopped is what tells Anvil this deployment can stop.
      stopped = anvil.stopped
    }
  }

  # Repository variables for CI, enough to sign in and push the service's
  # image. There is no ANVIL_GCP_SERVICE, so the template's deploy job
  # doesn't run. The VM pulls the image when it starts.
  exports = {
    ANVIL_GCP_PROJECT                    = component.vm.ci.project
    ANVIL_GCP_REGION                     = component.vm.ci.region
    ANVIL_GCP_IMAGE                      = component.vm.ci.image
    ANVIL_GCP_SERVICE_ACCOUNT            = component.vm.ci.service_account
    ANVIL_GCP_WORKLOAD_IDENTITY_PROVIDER = component.vm.ci.workload_identity_provider
  }

  status {
    kind        = "compute_instance"
    id          = component.vm.vm.id
    console_url = component.vm.vm.console_url
    # Where players connect, on the first port: the DNS name, such as
    # survival.apps.laratechs.com:25565, or the static IP when DNS is off,
    # such as 34.1.2.3:25565.
    address = component.vm.vm.address
  }

  lifecycle {
    # A force delete destroys everything this deployment created: the VM,
    # its disk, address and firewall rules, its DNS record, its images and
    # its service accounts. The disk's snapshots are kept for
    # snapshot_retention_days.
    destroy_on_delete = ["vm"]
    # The disk holds the service's data, and the image repository holds the
    # images CI pushed.
    stateful = [
      "vm.google_compute_disk.data",
      "vm.google_artifact_registry_repository.this",
    ]
  }
}
