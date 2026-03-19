#!/bin/bash
set -euo pipefail

# =============================================================================
# Destroy GKE Cluster
# =============================================================================
# Usage:
#   ./scripts/destroy-cluster.sh dev          # Destroy dev cluster
#   ./scripts/destroy-cluster.sh staging      # Destroy staging cluster
#   ./scripts/destroy-cluster.sh prod         # Destroy prod cluster (with extra confirmation)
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
    echo "  dev       - Destroy development cluster"
    echo "  staging   - Destroy staging cluster"
    echo "  prod      - Destroy production cluster (requires extra confirmation)"
    exit 1
}

if [[ -z "$ENV" ]] || [[ ! "$ENV" =~ ^(dev|staging|prod)$ ]]; then
    usage
fi

ENV_DIR="$PROJECT_DIR/terraform/environments/$ENV"

echo -e "${RED}========================================${NC}"
echo -e "${RED}  GKE Cluster DESTRUCTION - ${ENV}${NC}"
echo -e "${RED}========================================${NC}"
echo ""

# Safety checks
if [[ "$ENV" == "prod" ]]; then
    echo -e "${RED}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!${NC}"
    echo -e "${RED}  DANGER: You are about to DESTROY PRODUCTION!${NC}"
    echo -e "${RED}  This action is IRREVERSIBLE!${NC}"
    echo -e "${RED}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!${NC}"
    echo ""
    read -p "Type the environment name 'prod' to confirm: " confirm1
    if [[ "$confirm1" != "prod" ]]; then
        echo "Aborted."
        exit 1
    fi
    read -p "Type 'destroy' to double-confirm: " confirm2
    if [[ "$confirm2" != "destroy" ]]; then
        echo "Aborted."
        exit 1
    fi
    echo ""
elif [[ "$ENV" == "staging" ]]; then
    echo -e "${YELLOW}WARNING: You are about to destroy the staging cluster.${NC}"
    read -p "Type 'yes' to confirm: " confirm
    if [[ "$confirm" != "yes" ]]; then
        echo "Aborted."
        exit 1
    fi
    echo ""
else
    read -p "Destroy the ${ENV} cluster? (yes/no): " confirm
    if [[ "$confirm" != "yes" ]]; then
        echo "Aborted."
        exit 1
    fi
    echo ""
fi

# Check prerequisites
echo -e "${YELLOW}[1/4] Checking prerequisites...${NC}"
if ! command -v terraform &> /dev/null; then
    echo -e "${RED}Error: terraform is not installed.${NC}"
    exit 1
fi

PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
echo -e "  GCP Project: ${GREEN}${PROJECT_ID}${NC}"
echo ""

# Remove kubectl context (best effort)
echo -e "${YELLOW}[2/4] Cleaning up kubectl context...${NC}"
CLUSTER_NAME=$(cd "$ENV_DIR" && terraform output -raw cluster_name 2>/dev/null || echo "")
if [[ -n "$CLUSTER_NAME" ]]; then
    # GKE context names follow a specific pattern
    CONTEXT="gke_${PROJECT_ID}_$(cd "$ENV_DIR" && terraform output -raw cluster_location 2>/dev/null || echo "us-central1")_${CLUSTER_NAME}"
    kubectl config delete-context "$CONTEXT" 2>/dev/null || true
    echo "  Removed kubectl context: $CONTEXT"
fi
echo ""

# Terraform plan -destroy
echo -e "${YELLOW}[3/4] Planning destruction...${NC}"
cd "$ENV_DIR"
terraform init -upgrade 2>/dev/null
terraform plan -destroy -out="${ENV}-destroy.tfplan"
echo ""

# Terraform destroy
echo -e "${YELLOW}[4/4] Destroying infrastructure...${NC}"
terraform apply "${ENV}-destroy.tfplan"

# Cleanup
rm -f "${ENV_DIR}/${ENV}-destroy.tfplan"

echo ""
echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}  ${ENV} cluster destroyed successfully${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""
echo "  All GCP resources for the ${ENV} environment have been removed."
echo "  State file has been updated."
echo ""
if [[ "$ENV" == "dev" ]]; then
    echo "  Tip: Re-create anytime with: ./scripts/create-cluster.sh dev"
fi
