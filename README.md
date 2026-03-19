# Terraform GKE Project

Production-grade Google Kubernetes Engine (GKE) infrastructure with Terraform, designed for learning and real-world deployment.

## Architecture

```
                         ┌──────────────────────────────────────────┐
                         │           GCP Project                    │
                         │                                          │
  ┌──────────────────────┼──────────────────────────────────────────┼──────────────┐
  │                      │                                          │              │
  │  ┌───────────────────┼──────────────────────────────────────────┼───────────┐  │
  │  │                   │     VPC Network (Custom Mode)            │           │  │
  │  │                   │                                          │           │  │
  │  │  ┌────────────────┴──────────────┐  ┌────────────────────────┴────────┐  │  │
  │  │  │     Public Subnet             │  │       Private Subnet            │  │  │
  │  │  │     10.x.0.0/20              │  │       10.x.16.0/20             │  │  │
  │  │  │                               │  │  Secondary Ranges:             │  │  │
  │  │  │  ┌─────────────────────────┐  │  │    Pods: 10.100.0.0/16        │  │  │
  │  │  │  │  Cloud Load Balancer    │  │  │    Svcs: 10.200.0.0/16        │  │  │
  │  │  │  │  (L4/L7)               │  │  │  ┌──────────────────────────┐  │  │  │
  │  │  │  └─────────────────────────┘  │  │  │     GKE Cluster          │  │  │  │
  │  │  │                               │  │  │  ┌────────────────────┐  │  │  │  │
  │  │  │  ┌─────────────────────────┐  │  │  │  │  System Node Pool  │  │  │  │  │
  │  │  │  │  Cloud NAT              │  │  │  │  │  (ON_DEMAND)       │  │  │  │  │
  │  │  │  │  + Cloud Router         │──┼──┼──┤  ├────────────────────┤  │  │  │  │
  │  │  │  │  (Outbound Internet)    │  │  │  │  │  Spot Node Pool    │  │  │  │  │
  │  │  │  └─────────────────────────┘  │  │  │  │  (Cost Savings)    │  │  │  │  │
  │  │  └───────────────────────────────┘  │  │  └────────────────────┘  │  │  │  │
  │  │                                     │  └──────────────────────────┘  │  │  │
  │  │  ┌──────────────────────────────────┤                                │  │  │
  │  │  │  Firewall Rules                  │  ┌─────────────────────────┐  │  │  │
  │  │  │  - Ingress/Egress policies       │  │  Cloud KMS              │  │  │  │
  │  │  │  - Health check allow            │  │  - Secret encryption    │  │  │  │
  │  │  └──────────────────────────────────┘  └─────────────────────────┘  │  │  │
  │  └─────────────────────────────────────────────────────────────────────┘  │  │
  │                                                                           │  │
  │  ┌─────────────────────────┐  ┌─────────────────────────┐                 │  │
  │  │  Workload Identity      │  │  Cloud Operations        │                │  │
  │  │  - K8s SA → GCP SA      │  │  - Cloud Logging         │                │  │
  │  │  - Least privilege      │  │  - Cloud Monitoring      │                │  │
  │  └─────────────────────────┘  └─────────────────────────┘                 │  │
  └───────────────────────────────────────────────────────────────────────────┘  │
                         └──────────────────────────────────────────┘
```

## Learning Path

| # | Document | Topic | Time |
|---|----------|-------|------|
| 1 | [Fundamentals](docs/01-fundamentals.md) | Terraform core concepts with GCP | 1 hr |
| 2 | [Internals](docs/02-internals.md) | How Terraform works under the hood | 1 hr |
| 3 | [Project Structure](docs/03-project-structure.md) | Module design patterns | 45 min |
| 4 | [GKE Production](docs/04-gke-production.md) | GKE architecture & implementation | 1.5 hr |
| 5 | [Helm & Kubernetes](docs/05-helm-kubernetes.md) | Terraform + Helm + K8s integration | 1 hr |
| 6 | [Security & Scaling](docs/06-security-scaling.md) | Security, scaling, cost optimization | 1.5 hr |
| 7 | [Testing](docs/07-testing.md) | Testing, CI/CD, safe rollouts | 1 hr |
| 8 | [Debugging](docs/08-debugging-war-stories.md) | Real production failures & fixes | 1 hr |
| 9 | [Visual Explanations](docs/09-visual-explanations.md) | ASCII diagrams, mental models | 45 min |
| 10 | [Interview Questions](docs/10-interview-questions.md) | Interview prep (junior to staff) | 2 hr |

## Quick Start

```bash
# 1. Prerequisites
./scripts/setup.sh

# 2. Bootstrap state backend
cd terraform/bootstrap
terraform init && terraform apply -var="project_id=YOUR_PROJECT_ID"

# 3. Deploy dev environment
cd ../environments/dev
terraform init && terraform plan
terraform apply

# 4. Connect to cluster
gcloud container clusters get-credentials myapp-dev --region us-central1 --project YOUR_PROJECT_ID

# 5. Verify
kubectl get nodes
```

## Environments & Costs

| Environment | Zones | Nodes | Machine Type | Monthly Cost |
|------------|-------|-------|-------------|-------------|
| Dev | 2 | 2-3 system + 0-5 spot | e2-standard-2 | $120-180 |
| Staging | 2 | 2-3 system + 1-5 spot | e2-standard-4 | $250-350 |
| Prod | 3 | 3-5 system + 2-10 spot | e2-standard-4 | $450-750 |

## Prerequisites

- Google Cloud SDK (gcloud) >= 450.0
- Terraform >= 1.6.0
- kubectl >= 1.28
- Helm >= 3.12
- A GCP project with billing enabled

## Project Structure

```
terraform-gke-project/
├── terraform/
│   ├── bootstrap/          # GCS bucket state backend + API enablement
│   ├── modules/
│   │   ├── vpc/            # VPC, subnets, Cloud NAT, firewall rules
│   │   ├── gke/            # GKE cluster, node pools, Workload Identity
│   │   ├── iam/            # Service accounts, IAM bindings
│   │   └── addons/         # 18 Kubernetes add-on modules
│   ├── environments/
│   │   ├── dev/            # Cost-optimized development
│   │   ├── staging/        # Production-like, reduced scale
│   │   └── prod/           # Full HA, all features
│   └── examples/           # Standalone examples
├── docs/                   # 10 learning documents
├── scripts/                # Automation scripts
└── .github/workflows/      # CI/CD pipeline
```
