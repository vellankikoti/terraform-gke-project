# =============================================================================
# GCP VPC Network Module
# =============================================================================
# Production-grade VPC with public/private subnets, secondary ranges for GKE,
# Cloud NAT, firewall rules, and Private Google Access.
# =============================================================================

# -----------------------------------------------------------------------------
# VPC Network
# -----------------------------------------------------------------------------

resource "google_compute_network" "main" {
  name                    = "vpc-${var.name_prefix}"
  project                 = var.project_id
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"
}

# -----------------------------------------------------------------------------
# Public Subnet
# -----------------------------------------------------------------------------

resource "google_compute_subnetwork" "public" {
  name                     = "snet-${var.name_prefix}-public"
  project                  = var.project_id
  region                   = var.region
  network                  = google_compute_network.main.id
  ip_cidr_range            = cidrsubnet(var.vpc_cidr, 4, 0)
  private_ip_google_access = var.enable_private_google_access

  log_config {
    aggregation_interval = var.enable_flow_logs ? "INTERVAL_5_SEC" : null
    flow_sampling        = var.enable_flow_logs ? 0.5 : 0
    metadata             = var.enable_flow_logs ? "INCLUDE_ALL_METADATA" : null
  }
}

# -----------------------------------------------------------------------------
# Private Subnet (for GKE nodes) with Secondary Ranges
# -----------------------------------------------------------------------------

resource "google_compute_subnetwork" "private" {
  name                     = "snet-${var.name_prefix}-private"
  project                  = var.project_id
  region                   = var.region
  network                  = google_compute_network.main.id
  ip_cidr_range            = cidrsubnet(var.vpc_cidr, 4, 1)
  private_ip_google_access = true

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = var.pods_cidr
  }

  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = var.services_cidr
  }

  log_config {
    aggregation_interval = var.enable_flow_logs ? "INTERVAL_5_SEC" : null
    flow_sampling        = var.enable_flow_logs ? 0.5 : 0
    metadata             = var.enable_flow_logs ? "INCLUDE_ALL_METADATA" : null
  }
}

# -----------------------------------------------------------------------------
# Database Subnet (optional)
# -----------------------------------------------------------------------------

resource "google_compute_subnetwork" "database" {
  count                    = var.create_database_subnets ? 1 : 0
  name                     = "snet-${var.name_prefix}-db"
  project                  = var.project_id
  region                   = var.region
  network                  = google_compute_network.main.id
  ip_cidr_range            = cidrsubnet(var.vpc_cidr, 4, 2)
  private_ip_google_access = true
}

# Private Service Access (for Cloud SQL, Memorystore, etc.)
resource "google_compute_global_address" "private_service" {
  count         = var.create_database_subnets ? 1 : 0
  name          = "psa-${var.name_prefix}"
  project       = var.project_id
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  prefix_length = 16
  network       = google_compute_network.main.id
}

resource "google_service_networking_connection" "private_service" {
  count                   = var.create_database_subnets ? 1 : 0
  network                 = google_compute_network.main.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.private_service[0].name]
}

# -----------------------------------------------------------------------------
# Cloud Router + Cloud NAT
# -----------------------------------------------------------------------------

resource "google_compute_router" "main" {
  count   = var.enable_nat ? 1 : 0
  name    = "router-${var.name_prefix}"
  project = var.project_id
  region  = var.region
  network = google_compute_network.main.id

  bgp {
    asn = 64514
  }
}

resource "google_compute_router_nat" "main" {
  count                              = var.enable_nat ? 1 : 0
  name                               = "nat-${var.name_prefix}"
  project                            = var.project_id
  router                             = google_compute_router.main[0].name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "LIST_OF_SUBNETWORKS"

  subnetwork {
    name                    = google_compute_subnetwork.private.id
    source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
  }

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# -----------------------------------------------------------------------------
# Firewall Rules
# -----------------------------------------------------------------------------

resource "google_compute_firewall" "allow_internal" {
  name    = "fw-${var.name_prefix}-allow-internal"
  project = var.project_id
  network = google_compute_network.main.name

  allow {
    protocol = "tcp"
  }
  allow {
    protocol = "udp"
  }
  allow {
    protocol = "icmp"
  }

  source_ranges = [var.vpc_cidr, var.pods_cidr, var.services_cidr]
  priority      = 1000
}

resource "google_compute_firewall" "allow_health_checks" {
  name    = "fw-${var.name_prefix}-allow-health-checks"
  project = var.project_id
  network = google_compute_network.main.name

  allow {
    protocol = "tcp"
  }

  # Google Cloud health check ranges
  source_ranges = ["130.211.0.0/22", "35.191.0.0/16"]
  priority      = 1000
}

resource "google_compute_firewall" "deny_all_ingress" {
  name    = "fw-${var.name_prefix}-deny-all-ingress"
  project = var.project_id
  network = google_compute_network.main.name

  deny {
    protocol = "all"
  }

  source_ranges = ["0.0.0.0/0"]
  priority      = 65534
}
