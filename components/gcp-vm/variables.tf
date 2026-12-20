variable "service" {
  description = "The Anvil service name. It names the VM, its disk, address, firewall rules and image repository."
  type        = string
}

variable "repository" {
  description = "The service's GitHub repository, as owner/name. Only its workflows can push images."
  type        = string
}

variable "project_id" {
  description = "The shared project the VM runs in."
  type        = string
}

variable "region" {
  description = "The region of the image repository, the static address and the disk's snapshots."
  type        = string
}

variable "zone" {
  description = "The zone of the VM and its disk. It must be in the region."
  type        = string
}

variable "workload_identity_provider" {
  description = "The Workload Identity Federation provider GitHub Actions signs in with, as projects/NUMBER/locations/global/workloadIdentityPools/POOL/providers/PROVIDER. It must map attribute.repository."
  type        = string
}

variable "ports" {
  description = "The ports the container publishes and the firewall opens, as PORT/PROTOCOL separated by commas, such as \"25565/tcp,19132/udp\". No other port is open. The first is the one players connect to."
  type        = string

  validation {
    condition     = alltrue([for p in split(",", var.ports) : can(regex("^[0-9]+/(tcp|udp)$", trimspace(p)))])
    error_message = "ports must be PORT/PROTOCOL separated by commas, with PROTOCOL tcp or udp, such as \"25565/tcp,19132/udp\"."
  }
}

variable "machine_type" {
  description = "The Compute Engine machine type of the VM, such as e2-standard-4."
  type        = string
}

variable "disk_size_gb" {
  description = "The size of the persistent disk mounted at /data, in GB. It can grow but never shrink."
  type        = number
}

variable "snapshot_retention_days" {
  description = "How many days each daily snapshot of the disk is kept."
  type        = number
}

variable "stopped" {
  description = "Whether the VM is turned off. A stopped VM keeps its disk, address and identities."
  type        = bool
}

variable "dns_zone" {
  description = "The name of the Cloudflare zone the VM's DNS record goes in, such as laratechs.com. Set it with dns_domain, or leave both \"\" for no record."
  type        = string
}

variable "dns_domain" {
  description = "The domain the VM's DNS name goes under: apps.laratechs.com gives <service>.apps.laratechs.com. It must be dns_zone or a name inside it. Set it with dns_zone, or leave both \"\" for no record."
  type        = string
}
