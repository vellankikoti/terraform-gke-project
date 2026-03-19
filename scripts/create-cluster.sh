#!/bin/bash
set -euo pipefail

# =============================================================================
# Create GKE Cluster
# =============================================================================
# Usage:
#   ./scripts/create-cluster.sh dev          # Create dev cluster
#   ./scripts/create-cluster.sh staging      # Create staging cluster
#   ./scripts/create-cluster.sh prod         # Create prod cluster (with confirmation)
# =============================================================================

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
PROJECT_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
ENV=${1:-""}

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

usage() {
    echo "Usage: $0 <environment>"
    echo ""
    echo "Environments:"
    echo "  dev       - Development cluster (~\$120-180/month)"
    echo "  staging   - Staging cluster (~\$250-350/month)"
    echo "  prod      - Production cluster (~\$450-750/month)"
    echo ""
    echo "Examples:"
    echo "  $0 dev"
    echo "  $0 staging"
    echo "  $0 prod"
    exit 1
}

if [[ -z "$ENV" ]] || [[ ! "$ENV" =~ ^(dev|staging|prod)$ ]]; then
    usage
fi

ENV_DIR="$PROJECT_DIR/terraform/environments/$ENV"

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}  GKE Cluster Creation - ${ENV}${NC}"
echo -e "${BLUE}========================================${NC}"
echo ""

# Production safety check
if [[ "$ENV" == "prod" ]]; then
    echo -e "${RED}WARNING: You are about to create a PRODUCTION cluster!${NC}"
    echo -e "${RED}This will incur significant GCP costs (~\$450-750/month).${NC}"
    echo ""
    read -p "Type 'create-prod' to confirm: " confirm
    if [[ "$confirm" != "create-prod" ]]; then
        echo "Aborted."
        exit 1
    fi
    echo ""
fi

# Check prerequisites
echo -e "${YELLOW}[1/6] Checking prerequisites...${NC}"

if ! command -v terraform &> /dev/null; then
    echo -e "${RED}Error: terraform is not installed. Run ./scripts/setup.sh first.${NC}"
    exit 1
fi

if ! command -v gcloud &> /dev/null; then
    echo -e "${RED}Error: gcloud CLI is not installed. Run ./scripts/setup.sh first.${NC}"
    exit 1
fi

# Check GCP authentication
if ! gcloud auth list --filter=status:ACTIVE --format="value(account)" &> /dev/null; then
    echo -e "${RED}Error: Not authenticated with GCP. Run 'gcloud auth login' first.${NC}"
    exit 1
fi

PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
ACCOUNT=$(gcloud auth list --filter=status:ACTIVE --format="value(account)" 2>/dev/null | head -1)
echo -e "  GCP Project:  ${GREEN}${PROJECT_ID}${NC}"
echo -e "  Account:      ${GREEN}${ACCOUNT}${NC}"
echo ""

# Check if Application Default Credentials are set
if ! gcloud auth application-default print-access-token &> /dev/null 2>&1; then
    echo -e "${YELLOW}  Warning: Application Default Credentials not set.${NC}"
    echo -e "${YELLOW}  Running: gcloud auth application-default login${NC}"
    gcloud auth application-default login
fi

# Check if tfvars exists
if [[ ! -f "$ENV_DIR/terraform.tfvars" ]]; then
    if [[ -f "$ENV_DIR/terraform.tfvars.example" ]]; then
        echo -e "${YELLOW}  No terraform.tfvars found. Copying from example...${NC}"
        cp "$ENV_DIR/terraform.tfvars.example" "$ENV_DIR/terraform.tfvars"
        # Auto-fill project_id if possible
        if [[ -n "$PROJECT_ID" ]]; then
            sed -i.bak "s/my-gcp-project-id/${PROJECT_ID}/g" "$ENV_DIR/terraform.tfvars" 2>/dev/null || \
            sed -i '' "s/my-gcp-project-id/${PROJECT_ID}/g" "$ENV_DIR/terraform.tfvars" 2>/dev/null || true
            rm -f "$ENV_DIR/terraform.tfvars.bak"
        fi
        echo -e "${YELLOW}  Please review and edit: $ENV_DIR/terraform.tfvars${NC}"
        echo ""
    fi
fi

# Terraform Init
echo -e "${YELLOW}[2/6] Initializing Terraform...${NC}"
cd "$ENV_DIR"
terraform init -upgrade
echo ""

# Terraform Validate
echo -e "${YELLOW}[3/6] Validating configuration...${NC}"
terraform validate
echo ""

# Terraform Plan
echo -e "${YELLOW}[4/6] Planning infrastructure...${NC}"
terraform plan -out="${ENV}.tfplan"
echo ""

# Confirm apply
echo -e "${YELLOW}[5/6] Applying infrastructure...${NC}"
if [[ "$ENV" != "prod" ]]; then
    read -p "Apply the plan above? (yes/no): " apply_confirm
    if [[ "$apply_confirm" != "yes" ]]; then
        echo "Aborted. Plan saved at: ${ENV_DIR}/${ENV}.tfplan"
        exit 0
    fi
fi
terraform apply "${ENV}.tfplan"
echo ""

# Post-apply: Configure kubectl
echo -e "${YELLOW}[6/6] Configuring kubectl...${NC}"
CLUSTER_NAME=$(terraform output -raw cluster_name 2>/dev/null || echo "")
REGION=$(terraform output -raw cluster_location 2>/dev/null || echo "us-central1")

if [[ -n "$CLUSTER_NAME" ]]; then
    echo "  Running: gcloud container clusters get-credentials $CLUSTER_NAME --region $REGION --project $PROJECT_ID"
    gcloud container clusters get-credentials "$CLUSTER_NAME" --region "$REGION" --project "$PROJECT_ID"
    echo ""

    echo -e "${GREEN}========================================${NC}"
    echo -e "${GREEN}  Cluster Created Successfully!${NC}"
    echo -e "${GREEN}========================================${NC}"
    echo ""
    echo "  Cluster:  $CLUSTER_NAME"
    echo "  Region:   $REGION"
    echo "  Project:  $PROJECT_ID"
    echo ""
    echo "  Verify with:"
    echo "    kubectl get nodes"
    echo "    kubectl get pods -A"
    echo ""
else
    echo -e "${GREEN}Infrastructure created. Check Terraform outputs for cluster details.${NC}"
fi

# Cleanup plan file
rm -f "${ENV_DIR}/${ENV}.tfplan"
