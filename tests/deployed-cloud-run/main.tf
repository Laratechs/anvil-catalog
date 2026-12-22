# A Cloud Run service after a team's deploy, with a value for every setting
# the team can change. tests/cases/gcp.tftest.hcl plans the gcp-cloud-run
# component against it and expects no changes.

terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }
}

resource "google_cloud_run_v2_service" "this" {
  project              = "shared"
  location             = "us-central1"
  name                 = "orders"
  labels               = { managed-by = "anvil", anvil-service = "orders" }
  ingress              = "INGRESS_TRAFFIC_ALL"
  invoker_iam_disabled = true
  deletion_protection  = false

  annotations      = { team = "orders" }
  client           = "gcloud"
  client_version   = "570.0.0"
  custom_audiences = ["https://orders.example.com"]
  description      = "Takes orders"
  launch_stage     = "BETA"

  binary_authorization {
    use_default = true
  }
  build_config {
    function_target = "orders"
  }
  scaling {
    min_instance_count = 1
  }
  traffic {
    type    = "TRAFFIC_TARGET_ALLOCATION_TYPE_LATEST"
    percent = 100
    tag     = "live"
  }

  template {
    service_account                  = "ci-orders@shared.iam.gserviceaccount.com" # the mocked email of every service account
    annotations                      = { team = "orders" }
    encryption_key                   = "projects/shared/locations/us-central1/keyRings/r/cryptoKeys/k"
    execution_environment            = "EXECUTION_ENVIRONMENT_GEN2"
    gpu_zonal_redundancy_disabled    = true
    labels                           = { team = "orders" }
    max_instance_request_concurrency = 10
    revision                         = "orders-00002-abc"
    session_affinity                 = true
    timeout                          = "900s"

    node_selector {
      accelerator = "nvidia-l4"
    }
    scaling {
      min_instance_count = 1
      max_instance_count = 3
    }
    volumes {
      name = "scratch"
      empty_dir {
        medium     = "MEMORY"
        size_limit = "128Mi"
      }
    }
    vpc_access {
      egress = "ALL_TRAFFIC"
      network_interfaces {
        network = "default"
      }
    }
    containers {
      name  = "app"
      image = "us-central1-docker.pkg.dev/shared/orders/orders@sha256:1111"
      ports {
        container_port = 9000
      }
      env {
        name  = "LOG_LEVEL"
        value = "debug"
      }
      env {
        name = "DB_PASSWORD"
        value_source {
          secret_key_ref {
            secret  = "orders-db-password"
            version = "latest"
          }
        }
      }
      resources {
        cpu_idle          = false
        startup_cpu_boost = true
        limits            = { cpu = "2", memory = "1Gi" }
      }
      startup_probe {
        http_get {
          path = "/healthz"
        }
      }
      liveness_probe {
        http_get {
          path = "/healthz"
        }
      }
      volume_mounts {
        name       = "scratch"
        mount_path = "/scratch"
      }
    }
    containers {
      name  = "sidecar"
      image = "us-docker.pkg.dev/cloud-ops-agents-artifacts/cloud-run-gmp-sidecar/cloud-run-gmp-sidecar:1.2.0"
    }
  }
}

output "service" {
  value = google_cloud_run_v2_service.this
}
