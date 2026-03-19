# Project Index: terraform-gke-project

Complete file index for the Terraform GKE production infrastructure project.

---

## Root Files

| File | Purpose |
|------|---------|
| [README.md](README.md) | Project overview and quick start |
| [GETTING_STARTED.md](GETTING_STARTED.md) | Step-by-step deployment guide |
| [INDEX.md](INDEX.md) | This file -- complete project index |
| [Makefile](Makefile) | Developer workflow shortcuts (make plan, make apply, etc.) |
| [.gitignore](.gitignore) | Git ignore rules for Terraform files |
| [.pre-commit-config.yaml](.pre-commit-config.yaml) | Pre-commit hooks for formatting and linting |

---

## Documentation (docs/)

Comprehensive learning documentation covering GCP, GKE, and Terraform concepts.

| File | Title | Topics |
|------|-------|--------|
| [docs/01-fundamentals.md](docs/01-fundamentals.md) | Terraform Core Concepts with GCP | HCL syntax, providers (google, google-beta), resources, data sources, variables, locals, outputs, state management with GCS, GCP projects/regions/zones/labels |
| [docs/02-internals.md](docs/02-internals.md) | How Terraform Works Under the Hood | Provider architecture, gRPC protocol, state file internals, GCS backend, dependency graph, resource addressing, plan algorithm, refresh behavior, locking |
| [docs/03-project-structure.md](docs/03-project-structure.md) | Module Design Patterns | Module composition for GCP, root vs child modules, environment separation, variable inheritance, module versioning, anti-patterns, workspaces vs directories |
| [docs/04-gke-production.md](docs/04-gke-production.md) | GKE Architecture Deep Dive | VPC-native clusters, secondary IP ranges, Workload Identity, private clusters, release channels, Dataplane V2, Shielded Nodes, Binary Authorization, NAP, Autopilot vs Standard, complete production config |
| [docs/05-helm-kubernetes.md](docs/05-helm-kubernetes.md) | Terraform + Helm + K8s Integration | Helm provider with GKE, google_client_config auth pattern, deploying charts (ingress-nginx, cert-manager, external-dns, prometheus), Gateway API, Managed Prometheus, GKE Managed Certs |
| [docs/06-security-scaling.md](docs/06-security-scaling.md) | Security, Scaling, Cost Optimization | GCP firewall rules, Cloud KMS, Workload Identity deep dive, Binary Authorization, Security Command Center, HPA/VPA/CA/NAP, Spot VMs, CUDs, machine family selection, cost dashboard |
| [docs/07-testing.md](docs/07-testing.md) | Testing Strategies | terraform test, Terratest (Go), tflint, tfsec/Trivy, checkov, OPA/conftest, CI/CD with GitHub Actions + WIF, CI/CD with Cloud Build, pre-commit hooks |
| [docs/08-debugging-war-stories.md](docs/08-debugging-war-stories.md) | Real GKE Production Failures | IP exhaustion, private cluster unreachable, Workload Identity errors, node pool upgrade stalls, Cloud NAT port exhaustion, Dataplane V2 network policy, state lock, quota exceeded, PV mount failures, DNS failures |
| [docs/09-visual-explanations.md](docs/09-visual-explanations.md) | ASCII Diagrams | GCP networking architecture, GKE cluster internals, Workload Identity flow, VPC-native networking, Cloud NAT flow, private cluster architecture, autoscaling layers, module dependency graph, CI/CD pipeline, request flow |
| [docs/10-interview-questions.md](docs/10-interview-questions.md) | Interview Preparation | Junior through Staff level questions, GKE architecture, GCP networking, GCP security, Terraform deep dive, scenario-based questions, system design, key numbers to know |

---

## Terraform Configuration (terraform/)

### Bootstrap

One-time setup for state management and API enablement.

| File | Purpose |
|------|---------|
| [terraform/bootstrap/main.tf](terraform/bootstrap/main.tf) | GCS state bucket, API enablement |

### Modules

Reusable infrastructure components. Each module has `main.tf`, `variables.tf`, and `outputs.tf`.

#### Core Modules

| Module | Path | Purpose |
|--------|------|---------|
| VPC | [terraform/modules/vpc/](terraform/modules/vpc/) | VPC network, subnet with secondary ranges, Cloud Router, Cloud NAT, firewall rules |
| GKE | [terraform/modules/gke/](terraform/modules/gke/) | GKE cluster, node pools, autoscaling, Workload Identity, private cluster config |
| IAM | [terraform/modules/iam/](terraform/modules/iam/) | Service accounts, IAM bindings, Workload Identity bindings |

#### Addon Modules (Helm Charts)

| Module | Path | Purpose |
|--------|------|---------|
| Ingress NGINX | [terraform/modules/addons/ingress-nginx/](terraform/modules/addons/ingress-nginx/) | NGINX Ingress Controller |
| cert-manager | [terraform/modules/addons/cert-manager/](terraform/modules/addons/cert-manager/) | TLS certificate management |
| external-dns | [terraform/modules/addons/external-dns/](terraform/modules/addons/external-dns/) | Automatic DNS record management |
| Prometheus | [terraform/modules/addons/prometheus/](terraform/modules/addons/prometheus/) | Monitoring and alerting |
| Grafana | [terraform/modules/addons/grafana/](terraform/modules/addons/grafana/) | Dashboards and visualization |
| Cluster Autoscaler | [terraform/modules/addons/cluster-autoscaler/](terraform/modules/addons/cluster-autoscaler/) | Node autoscaling |
| Metrics Server | [terraform/modules/addons/metrics-server/](terraform/modules/addons/metrics-server/) | Resource metrics for HPA |
| PD CSI Driver | [terraform/modules/addons/pd-csi-driver/](terraform/modules/addons/pd-csi-driver/) | Persistent Disk storage |
| Filestore CSI Driver | [terraform/modules/addons/filestore-csi-driver/](terraform/modules/addons/filestore-csi-driver/) | Filestore (NFS) storage |
| GKE Managed Certs | [terraform/modules/addons/gke-managed-certs/](terraform/modules/addons/gke-managed-certs/) | Google-managed TLS certificates |
| OTel Collector | [terraform/modules/addons/otel-collector/](terraform/modules/addons/otel-collector/) | OpenTelemetry collector for traces |

### Environments

Environment-specific configurations that compose modules with concrete values.

| Environment | Path | Key Characteristics |
|-------------|------|-------------------|
| Dev | [terraform/environments/dev/](terraform/environments/dev/) | Small nodes, Spot VMs, relaxed security, single zone optional |
| Staging | [terraform/environments/staging/](terraform/environments/staging/) | Medium nodes, mixed Spot, moderate security |
| Prod | [terraform/environments/prod/](terraform/environments/prod/) | Large nodes, on-demand, private cluster, full security |

Each environment contains:
- `main.tf` -- Module composition and provider configuration
- `variables.tf` -- Input variable declarations
- `outputs.tf` -- Output value declarations
- `terraform.tfvars.example` -- Template for environment-specific values

### Examples

Self-contained usage examples and demos.

| Example | Path | Description |
|---------|------|-------------|
| Simple App Deployment | [terraform/examples/simple-app-deployment/](terraform/examples/simple-app-deployment/) | Basic application deployment on GKE |
| Spot Instances | [terraform/examples/spot-instances/](terraform/examples/spot-instances/) | Using Spot VMs for cost savings |
| Multi-Team RBAC | [terraform/examples/multi-team-rbac/](terraform/examples/multi-team-rbac/) | Namespace-based multi-tenancy with RBAC |

---

## Scripts (scripts/)

| File | Purpose |
|------|---------|
| [scripts/setup.sh](scripts/setup.sh) | Initial project setup automation |
| [scripts/validate-all.sh](scripts/validate-all.sh) | Validate all Terraform environments |
| [scripts/cost-estimate.sh](scripts/cost-estimate.sh) | Cost estimation (Infracost integration) |

---

## CI/CD (.github/)

| File | Purpose |
|------|---------|
| [.github/workflows/terraform.yml](.github/workflows/terraform.yml) | GitHub Actions pipeline: lint, plan, apply, test |

---

## Architecture Overview

```
terraform-gke-project/
|
|-- README.md                          # Project overview
|-- GETTING_STARTED.md                 # Deployment guide
|-- INDEX.md                           # This index
|-- Makefile                           # Developer shortcuts
|-- .gitignore                         # Git rules
|-- .pre-commit-config.yaml            # Code quality hooks
|
|-- docs/                              # 10 learning documents
|   |-- 01-fundamentals.md
|   |-- 02-internals.md
|   |-- 03-project-structure.md
|   |-- 04-gke-production.md
|   |-- 05-helm-kubernetes.md
|   |-- 06-security-scaling.md
|   |-- 07-testing.md
|   |-- 08-debugging-war-stories.md
|   |-- 09-visual-explanations.md
|   |-- 10-interview-questions.md
|
|-- terraform/
|   |-- bootstrap/                     # One-time setup
|   |-- modules/                       # Reusable components
|   |   |-- vpc/                       #   Networking
|   |   |-- gke/                       #   Kubernetes cluster
|   |   |-- iam/                       #   Identity and access
|   |   |-- addons/                    #   11 Helm chart modules
|   |-- environments/                  # Per-environment configs
|   |   |-- dev/
|   |   |-- staging/
|   |   |-- prod/
|   |-- examples/                      # Usage examples
|
|-- scripts/                           # Helper scripts
|-- .github/workflows/                 # CI/CD pipelines
```

---

## Reading Order

For learning, read the documentation in this order:

1. **GETTING_STARTED.md** -- Set up your environment and deploy
2. **docs/01-fundamentals.md** -- Terraform basics with GCP
3. **docs/02-internals.md** -- How Terraform works internally
4. **docs/03-project-structure.md** -- Why this project is structured this way
5. **docs/04-gke-production.md** -- GKE architecture and features
6. **docs/05-helm-kubernetes.md** -- Deploying applications to GKE
7. **docs/06-security-scaling.md** -- Hardening and optimizing
8. **docs/07-testing.md** -- Testing and CI/CD
9. **docs/08-debugging-war-stories.md** -- Learning from real failures
10. **docs/09-visual-explanations.md** -- Reference diagrams
11. **docs/10-interview-questions.md** -- Test your knowledge

---

## Quick Reference

### Common Commands

```bash
# Format all Terraform files
make fmt

# Validate all environments
make validate

# Plan dev environment
make plan ENV=dev

# Apply dev environment
make apply ENV=dev

# Destroy dev environment
make destroy ENV=dev

# Run pre-commit hooks
pre-commit run --all-files

# Connect to cluster
gcloud container clusters get-credentials CLUSTER_NAME --region REGION --project PROJECT_ID
```

### Key Terraform Commands

```bash
terraform init                    # Initialize working directory
terraform plan -out=tfplan        # Preview changes
terraform apply tfplan            # Apply changes
terraform destroy                 # Destroy all resources
terraform state list              # List managed resources
terraform state show RESOURCE     # Show resource details
terraform import RESOURCE ID      # Import existing resource
terraform force-unlock LOCK_ID    # Release stuck lock
```
