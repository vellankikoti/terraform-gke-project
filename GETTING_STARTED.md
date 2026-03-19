# Getting Started: Deploying the GKE Project

This guide walks you through deploying the complete GKE infrastructure from scratch.

## Table of Contents
1. [Prerequisites](#prerequisites)
2. [GCP Project Setup](#gcp-project-setup)
3. [Authentication Setup](#authentication-setup)
4. [Bootstrap: State Bucket and APIs](#bootstrap-state-bucket-and-apis)
5. [Configure Environment Variables](#configure-environment-variables)
6. [Deploy Dev Environment](#deploy-dev-environment)
7. [Deploy Staging Environment](#deploy-staging-environment)
8. [Deploy Production Environment](#deploy-production-environment)
9. [Verify the Deployment](#verify-the-deployment)
10. [Connect to the Cluster](#connect-to-the-cluster)
11. [Deploy a Sample Application](#deploy-a-sample-application)
12. [Cleanup](#cleanup)
13. [Troubleshooting](#troubleshooting)

---

## Prerequisites

### Tools Required

Install the following tools before proceeding:

```bash
# 1. Terraform (>= 1.5.0)
brew install terraform
terraform version

# 2. Google Cloud SDK (gcloud)
brew install --cask google-cloud-sdk
gcloud version

# 3. kubectl
gcloud components install kubectl
kubectl version --client

# 4. Helm (>= 3.12)
brew install helm
helm version

# 5. Pre-commit (optional, for development)
brew install pre-commit
pre-commit --version

# 6. tflint (optional, for linting)
brew install tflint

# 7. Make (should be pre-installed on macOS)
make --version
```

### GCP Requirements

- A GCP account with billing enabled.
- Organization-level access (or at least project-level Owner/Editor).
- Sufficient quota for the resources being created.

---

## GCP Project Setup

### Step 1: Create a GCP Project

```bash
# Set your desired project ID
export PROJECT_ID="your-project-id"
export BILLING_ACCOUNT_ID="your-billing-account-id"
export ORG_ID="your-org-id"  # Optional, for org-level setup

# Create the project
gcloud projects create $PROJECT_ID \
  --name="GKE Terraform Project" \
  --organization=$ORG_ID

# Link billing
gcloud billing projects link $PROJECT_ID \
  --billing-account=$BILLING_ACCOUNT_ID

# Set as default project
gcloud config set project $PROJECT_ID
```

### Step 2: Enable Required APIs

```bash
gcloud services enable \
  container.googleapis.com \
  compute.googleapis.com \
  iam.googleapis.com \
  cloudresourcemanager.googleapis.com \
  servicenetworking.googleapis.com \
  logging.googleapis.com \
  monitoring.googleapis.com \
  cloudkms.googleapis.com \
  dns.googleapis.com \
  storage.googleapis.com \
  artifactregistry.googleapis.com \
  binaryauthorization.googleapis.com
```

---

## Authentication Setup

### Option A: Local Development (Application Default Credentials)

```bash
# Login with your Google account
gcloud auth login

# Set Application Default Credentials (used by Terraform)
gcloud auth application-default login

# Verify
gcloud auth list
gcloud config get-value project
```

### Option B: Service Account (Recommended for Automation)

```bash
# Create a service account for Terraform
gcloud iam service-accounts create terraform \
  --display-name="Terraform Service Account"

# Grant necessary roles
for ROLE in \
  roles/container.admin \
  roles/compute.admin \
  roles/iam.serviceAccountAdmin \
  roles/iam.serviceAccountUser \
  roles/resourcemanager.projectIamAdmin \
  roles/storage.admin \
  roles/logging.admin \
  roles/monitoring.admin; do
  gcloud projects add-iam-policy-binding $PROJECT_ID \
    --member="serviceAccount:terraform@${PROJECT_ID}.iam.gserviceaccount.com" \
    --role="$ROLE"
done

# For local development with the SA (not recommended for production):
gcloud iam service-accounts keys create ~/terraform-key.json \
  --iam-account=terraform@${PROJECT_ID}.iam.gserviceaccount.com

export GOOGLE_APPLICATION_CREDENTIALS=~/terraform-key.json
```

### Option C: Workload Identity Federation (Recommended for CI/CD)

See [docs/07-testing.md](docs/07-testing.md) for GitHub Actions + Workload Identity Federation setup.

---

## Bootstrap: State Bucket and APIs

The bootstrap step creates the GCS bucket for Terraform state storage.

```bash
cd terraform-gke-project/terraform/bootstrap

# Review the bootstrap configuration
cat main.tf

# Initialize Terraform (local state for bootstrap only)
terraform init

# Plan the bootstrap
terraform plan -var="project_id=$PROJECT_ID"

# Apply the bootstrap
terraform apply -var="project_id=$PROJECT_ID"

# Note the state bucket name from the output
export STATE_BUCKET=$(terraform output -raw state_bucket_name)
echo "State bucket: $STATE_BUCKET"
```

After bootstrap, you can optionally migrate the bootstrap state to GCS as well:

```bash
# Add backend configuration to bootstrap/main.tf:
# terraform { backend "gcs" { bucket = "STATE_BUCKET"; prefix = "bootstrap" } }
# Then run: terraform init -migrate-state
```

---

## Configure Environment Variables

### Step 1: Create terraform.tfvars for Dev

```bash
cd terraform-gke-project/terraform/environments/dev

# Copy the example file
cp terraform.tfvars.example terraform.tfvars

# Edit with your values
cat > terraform.tfvars << EOF
project_id  = "${PROJECT_ID}"
region      = "us-central1"
environment = "dev"
EOF
```

### Step 2: Update the Backend Configuration

Edit `main.tf` in the dev environment to use your state bucket:

```hcl
terraform {
  backend "gcs" {
    bucket = "YOUR_STATE_BUCKET_NAME"  # Replace with actual bucket name
    prefix = "gke/dev"
  }
}
```

---

## Deploy Dev Environment

```bash
cd terraform-gke-project/terraform/environments/dev

# Initialize (downloads providers, configures backend)
terraform init

# Validate the configuration
terraform validate

# Preview the changes
terraform plan -out=tfplan

# Review the plan output carefully!
# Look for:
#   - Number of resources to create
#   - Any "forces replacement" warnings
#   - The cluster name and region

# Apply when ready
terraform apply tfplan

# This will take 15-25 minutes for the initial deployment.
# GKE cluster creation alone takes 10-15 minutes.
```

### Expected Output

```
Apply complete! Resources: XX added, 0 changed, 0 destroyed.

Outputs:

cluster_endpoint = <sensitive>
cluster_name = "your-project-dev-gke"
kubeconfig_command = "gcloud container clusters get-credentials your-project-dev-gke --region us-central1 --project your-project-id"
```

---

## Deploy Staging Environment

```bash
cd terraform-gke-project/terraform/environments/staging

# Create terraform.tfvars
cat > terraform.tfvars << EOF
project_id  = "${PROJECT_ID}"
region      = "us-central1"
environment = "staging"
EOF

# Update backend prefix in main.tf to "gke/staging"

terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

---

## Deploy Production Environment

Production requires additional configuration for security:

```bash
cd terraform-gke-project/terraform/environments/prod

# Create terraform.tfvars with production values
cat > terraform.tfvars << EOF
project_id  = "${PROJECT_ID}"
region      = "us-central1"
environment = "prod"
EOF

# Update backend prefix in main.tf to "gke/prod"

terraform init
terraform plan -out=tfplan

# CAREFULLY review the plan for production!
# Verify:
#   - Private cluster is enabled
#   - Workload Identity is configured
#   - Node counts and machine types are correct
#   - Deletion protection is enabled

terraform apply tfplan
```

---

## Verify the Deployment

### Check Cluster Status

```bash
# List all clusters
gcloud container clusters list --project=$PROJECT_ID

# Describe the dev cluster
gcloud container clusters describe $(terraform output -raw cluster_name) \
  --region=us-central1 \
  --project=$PROJECT_ID \
  --format='table(name,status,currentNodeCount,currentMasterVersion)'
```

### Verify Terraform State

```bash
# List all resources managed by Terraform
terraform state list

# Check a specific resource
terraform state show module.gke.google_container_cluster.primary
```

---

## Connect to the Cluster

```bash
# Get credentials (use the command from Terraform output)
gcloud container clusters get-credentials $(terraform output -raw cluster_name) \
  --region=us-central1 \
  --project=$PROJECT_ID

# Verify connectivity
kubectl cluster-info
kubectl get nodes
kubectl get namespaces

# Check system pods
kubectl get pods -n kube-system
```

---

## Deploy a Sample Application

```bash
# Create a namespace
kubectl create namespace sample-app

# Deploy nginx
kubectl create deployment nginx --image=nginx:1.25 -n sample-app
kubectl expose deployment nginx --port=80 --type=ClusterIP -n sample-app

# Verify
kubectl get pods -n sample-app
kubectl get svc -n sample-app

# Test connectivity (from within the cluster)
kubectl run curl-test --rm -it --image=curlimages/curl -n sample-app -- \
  curl -s http://nginx.sample-app.svc.cluster.local

# Clean up
kubectl delete namespace sample-app
```

---

## Cleanup

### Destroy a Single Environment

```bash
cd terraform-gke-project/terraform/environments/dev

# Preview what will be destroyed
terraform plan -destroy

# Destroy all resources
terraform destroy

# Type "yes" to confirm
```

### Destroy All Environments

```bash
# Destroy in reverse order: prod -> staging -> dev
for env in prod staging dev; do
  cd terraform-gke-project/terraform/environments/$env
  terraform destroy -auto-approve
done
```

### Clean Up Bootstrap Resources

```bash
cd terraform-gke-project/terraform/bootstrap

# This destroys the state bucket -- make sure all environments are destroyed first!
terraform destroy -var="project_id=$PROJECT_ID"
```

### Delete the GCP Project (Nuclear Option)

```bash
# This deletes EVERYTHING in the project
gcloud projects delete $PROJECT_ID
```

---

## Troubleshooting

### Common Issues

**Issue: `terraform init` fails with backend error**
```
Error: Failed to get existing workspaces: storage: bucket doesn't exist
```
Solution: Run the bootstrap step first to create the state bucket.

**Issue: `terraform apply` fails with permission error**
```
Error: googleapi: Error 403: Required permission
```
Solution: Ensure your account/service account has the required IAM roles.
Check with: `gcloud projects get-iam-policy $PROJECT_ID`

**Issue: GKE cluster creation fails with quota error**
```
Error: ZONE_RESOURCE_POOL_EXHAUSTED
```
Solution: Try a different zone or region, or request a quota increase.

**Issue: Cannot connect to private cluster**
```
Unable to connect to the server: dial tcp ...: i/o timeout
```
Solution: Ensure your IP is in the master authorized networks list.
For private endpoint clusters, connect via VPN, IAP tunnel, or Cloud Shell.

**Issue: Helm release fails with authentication error**
```
Error: Kubernetes cluster unreachable
```
Solution: This usually means the GKE cluster is not yet ready when Helm tries to deploy.
Add `depends_on` to ensure Helm releases wait for the node pool to be ready.

**Issue: State lock error**
```
Error: Error acquiring the state lock
```
Solution: If a previous Terraform process crashed, use `terraform force-unlock <LOCK_ID>`.

### Getting Help

- [GKE Documentation](https://cloud.google.com/kubernetes-engine/docs)
- [Terraform Google Provider Documentation](https://registry.terraform.io/providers/hashicorp/google/latest/docs)
- [GKE Troubleshooting Guide](https://cloud.google.com/kubernetes-engine/docs/troubleshooting)
- Review the [docs/](docs/) directory for detailed explanations of each component.

---

## Next Steps

After successfully deploying the infrastructure:

1. Read through the [docs/](docs/) directory to understand each component.
2. Customize the `terraform.tfvars` for your specific needs.
3. Set up CI/CD using [docs/07-testing.md](docs/07-testing.md).
4. Review the security hardening checklist in [docs/06-security-scaling.md](docs/06-security-scaling.md).
5. Practice the debugging scenarios in [docs/08-debugging-war-stories.md](docs/08-debugging-war-stories.md).
