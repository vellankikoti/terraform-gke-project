#!/bin/bash
########################################
# GKE Node Pool Patching / Rotation Script
# Usage: ./scripts/patch-nodes.sh <environment> [node-pool-name] [--dry-run]
#
# Patches node pools by upgrading their images or performing rolling restarts.
#
# Features:
#   - Cordon and drain nodes gracefully
#   - Respect PodDisruptionBudgets
#   - Node pool image upgrade (gcloud container node-pools update)
#   - Rolling restart via surge upgrades
#   - Health checks after each node
#   - Support for specific node pool or all pools
########################################

set -euo pipefail

# --------------------------------------------------
# Color output helpers
# --------------------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
success() { echo -e "${GREEN}[SUCCESS]${NC} $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}    $*"; }
error()   { echo -e "${RED}[ERROR]${NC}   $*"; }

# --------------------------------------------------
# Parse arguments
# --------------------------------------------------
ENVIRONMENT="${1:-}"
NODE_POOL_NAME="${2:-all}"
DRY_RUN=false

for arg in "$@"; do
  if [[ "$arg" == "--dry-run" ]]; then
    DRY_RUN=true
    if [[ "$NODE_POOL_NAME" == "--dry-run" ]]; then
      NODE_POOL_NAME="all"
    fi
  fi
done

if [[ -z "$ENVIRONMENT" ]]; then
  error "Usage: $0 <environment> [node-pool-name|all] [--dry-run]"
  error ""
  error "  environment:     dev | staging | prod"
  error "  node-pool-name:  Name of the node pool to patch, or 'all' (default: all)"
  error "  --dry-run:       Show what would happen without making changes"
  error ""
  error "Examples:"
  error "  $0 dev                    # Patch all node pools in dev"
  error "  $0 staging system         # Patch only 'system' pool in staging"
  error "  $0 prod worker --dry-run  # Dry run for 'worker' pool in prod"
  exit 1
fi

# --------------------------------------------------
# Configuration
# --------------------------------------------------
PROJECT_ID="${GCP_PROJECT_ID:-}"
REGION="${GCP_REGION:-us-central1}"
CLUSTER_NAME="${CLUSTER_PREFIX:-myapp}-${ENVIRONMENT}"
DRAIN_TIMEOUT="${DRAIN_TIMEOUT:-300}"
DRAIN_GRACE_PERIOD="${DRAIN_GRACE_PERIOD:-60}"

case "$ENVIRONMENT" in
  dev|staging|prod) ;;
  *)
    error "Unknown environment: $ENVIRONMENT (expected dev, staging, or prod)"
    exit 1
    ;;
esac

if [[ -z "$PROJECT_ID" ]]; then
  PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)
  if [[ -z "$PROJECT_ID" ]]; then
    error "No GCP project set. Export GCP_PROJECT_ID or run 'gcloud config set project <id>'"
    exit 1
  fi
fi

info "============================================"
info "GKE Node Pool Patching"
info "============================================"
info "Environment:   $ENVIRONMENT"
info "Cluster:       $CLUSTER_NAME"
info "Project:       $PROJECT_ID"
info "Region:        $REGION"
info "Node Pool:     $NODE_POOL_NAME"
info "Drain Timeout: ${DRAIN_TIMEOUT}s"
info "Dry Run:       $DRY_RUN"
info "============================================"

# --------------------------------------------------
# Authenticate and verify cluster access
# --------------------------------------------------
info ""
info ">>> Verifying cluster access"

gcloud container clusters get-credentials "$CLUSTER_NAME" \
  --region "$REGION" \
  --project "$PROJECT_ID" 2>/dev/null

# --------------------------------------------------
# Determine which pools to patch
# --------------------------------------------------
ALL_POOLS=$(gcloud container node-pools list \
  --cluster "$CLUSTER_NAME" \
  --region "$REGION" \
  --project "$PROJECT_ID" \
  --format="value(name)" 2>/dev/null)

if [[ -z "$ALL_POOLS" ]]; then
  error "No node pools found for cluster $CLUSTER_NAME"
  exit 1
fi

if [[ "$NODE_POOL_NAME" == "all" ]]; then
  POOLS_TO_PATCH="$ALL_POOLS"
  info "Will patch all node pools: $(echo "$ALL_POOLS" | tr '\n' ', ')"
else
  if echo "$ALL_POOLS" | grep -qx "$NODE_POOL_NAME"; then
    POOLS_TO_PATCH="$NODE_POOL_NAME"
  else
    error "Node pool '$NODE_POOL_NAME' not found. Available pools:"
    echo "$ALL_POOLS" | sed 's/^/  - /'
    exit 1
  fi
fi

# --------------------------------------------------
# Function: Check node health
# --------------------------------------------------
check_node_health() {
  local pool_name="$1"
  local label_selector="cloud.google.com/gke-nodepool=$pool_name"

  info "Checking health of nodes in pool '$pool_name'..."

  local nodes
  nodes=$(kubectl get nodes -l "$label_selector" --no-headers 2>/dev/null || true)

  if [[ -z "$nodes" ]]; then
    warn "No nodes found for pool '$pool_name'"
    return 1
  fi

  local total
  total=$(echo "$nodes" | wc -l | tr -d ' ')
  local ready
  ready=$(echo "$nodes" | grep " Ready " | wc -l | tr -d ' ')

  if [[ "$ready" -eq "$total" ]]; then
    success "All $total nodes in pool '$pool_name' are Ready"
    return 0
  else
    warn "Only $ready/$total nodes in pool '$pool_name' are Ready"
    return 1
  fi
}

# --------------------------------------------------
# Function: Wait for node pool to be stable
# --------------------------------------------------
wait_for_pool_stable() {
  local pool_name="$1"
  local max_wait="${2:-600}"

  info "Waiting for node pool '$pool_name' to stabilize..."

  local elapsed=0
  local interval=15

  while [[ $elapsed -lt $max_wait ]]; do
    local status
    status=$(gcloud container node-pools describe "$pool_name" \
      --cluster "$CLUSTER_NAME" \
      --region "$REGION" \
      --project "$PROJECT_ID" \
      --format="value(status)" 2>/dev/null || echo "UNKNOWN")

    if [[ "$status" == "RUNNING" ]]; then
      success "Node pool '$pool_name' is RUNNING"
      return 0
    fi

    info "Node pool status: $status (waiting... ${elapsed}s/${max_wait}s)"
    sleep "$interval"
    elapsed=$((elapsed + interval))
  done

  warn "Node pool '$pool_name' did not stabilize within ${max_wait}s"
  return 1
}

# --------------------------------------------------
# Function: Cordon and drain a specific node
# --------------------------------------------------
cordon_and_drain_node() {
  local node_name="$1"

  info "Cordoning node $node_name..."
  if [[ "$DRY_RUN" == "true" ]]; then
    info "[DRY-RUN] kubectl cordon $node_name"
  else
    kubectl cordon "$node_name"
  fi

  info "Draining node $node_name (timeout: ${DRAIN_TIMEOUT}s, grace: ${DRAIN_GRACE_PERIOD}s)..."
  if [[ "$DRY_RUN" == "true" ]]; then
    info "[DRY-RUN] kubectl drain $node_name --ignore-daemonsets --delete-emptydir-data --timeout=${DRAIN_TIMEOUT}s --grace-period=${DRAIN_GRACE_PERIOD}"
  else
    kubectl drain "$node_name" \
      --ignore-daemonsets \
      --delete-emptydir-data \
      --timeout="${DRAIN_TIMEOUT}s" \
      --grace-period="$DRAIN_GRACE_PERIOD" \
      --force 2>&1 || {
        warn "Drain of node $node_name encountered issues. Checking PDB status..."
        kubectl get pdb --all-namespaces 2>/dev/null
        return 1
      }
  fi

  success "Node $node_name drained"
}

# --------------------------------------------------
# Function: Patch a single node pool via image upgrade
# --------------------------------------------------
patch_node_pool_image() {
  local pool_name="$1"

  info ""
  info "=== Patching node pool: $pool_name (Image Upgrade) ==="

  # Get current image info
  local current_image
  current_image=$(gcloud container node-pools describe "$pool_name" \
    --cluster "$CLUSTER_NAME" \
    --region "$REGION" \
    --project "$PROJECT_ID" \
    --format="value(config.imageType)" 2>/dev/null || echo "unknown")
  info "Current image type: $current_image"

  local current_version
  current_version=$(gcloud container node-pools describe "$pool_name" \
    --cluster "$CLUSTER_NAME" \
    --region "$REGION" \
    --project "$PROJECT_ID" \
    --format="value(version)" 2>/dev/null || echo "unknown")
  info "Current node version: $current_version"

  # Get node count
  local node_count
  node_count=$(kubectl get nodes -l "cloud.google.com/gke-nodepool=$pool_name" \
    --no-headers 2>/dev/null | wc -l | tr -d ' ')
  info "Node count: $node_count"

  # Check current surge upgrade settings
  local max_surge
  max_surge=$(gcloud container node-pools describe "$pool_name" \
    --cluster "$CLUSTER_NAME" \
    --region "$REGION" \
    --project "$PROJECT_ID" \
    --format="value(upgradeSettings.maxSurge)" 2>/dev/null || echo "1")

  local max_unavailable
  max_unavailable=$(gcloud container node-pools describe "$pool_name" \
    --cluster "$CLUSTER_NAME" \
    --region "$REGION" \
    --project "$PROJECT_ID" \
    --format="value(upgradeSettings.maxUnavailable)" 2>/dev/null || echo "0")

  info "Surge settings: maxSurge=$max_surge, maxUnavailable=$max_unavailable"

  # Pre-patch: verify PDBs won't block
  info "Checking PodDisruptionBudgets..."
  local blocking_pdbs
  blocking_pdbs=$(kubectl get pdb --all-namespaces -o json 2>/dev/null | \
    python3 -c "
import json, sys
data = json.load(sys.stdin)
for item in data.get('items', []):
    status = item.get('status', {})
    allowed = status.get('disruptionsAllowed', 0)
    name = item['metadata']['name']
    ns = item['metadata']['namespace']
    if allowed == 0:
        print(f'  WARNING: {ns}/{name} has disruptionsAllowed=0')
" 2>/dev/null || true)

  if [[ -n "$blocking_pdbs" ]]; then
    warn "PDBs that may block node drains:"
    echo "$blocking_pdbs"
    if [[ "$ENVIRONMENT" == "prod" ]]; then
      warn "Review PDBs before proceeding with prod patching."
    fi
  fi

  # Perform the node pool image upgrade
  info "Initiating node image upgrade for pool '$pool_name'..."
  if [[ "$DRY_RUN" == "true" ]]; then
    info "[DRY-RUN] gcloud container clusters upgrade $CLUSTER_NAME --node-pool=$pool_name --image-type=$current_image"
  else
    gcloud container clusters upgrade "$CLUSTER_NAME" \
      --region "$REGION" \
      --project "$PROJECT_ID" \
      --node-pool="$pool_name" \
      --quiet

    # Wait for the pool to be stable
    wait_for_pool_stable "$pool_name" 900

    # Post-patch health check
    check_node_health "$pool_name"
  fi
}

# --------------------------------------------------
# Function: Manual rolling restart (cordon/drain/delete)
# --------------------------------------------------
rolling_restart_pool() {
  local pool_name="$1"

  info ""
  info "=== Rolling restart of node pool: $pool_name ==="

  local nodes
  nodes=$(kubectl get nodes -l "cloud.google.com/gke-nodepool=$pool_name" \
    --no-headers -o custom-columns=NAME:.metadata.name 2>/dev/null)

  if [[ -z "$nodes" ]]; then
    warn "No nodes found in pool '$pool_name'"
    return
  fi

  local total
  total=$(echo "$nodes" | wc -l | tr -d ' ')
  local current=0

  for node_name in $nodes; do
    current=$((current + 1))
    info ""
    info "--- Node $current/$total: $node_name ---"

    # Cordon and drain
    cordon_and_drain_node "$node_name" || {
      warn "Failed to drain $node_name. Uncordoning and skipping."
      if [[ "$DRY_RUN" != "true" ]]; then
        kubectl uncordon "$node_name" 2>/dev/null || true
      fi
      continue
    }

    # Delete the node (GKE auto-repair will recreate it)
    info "Deleting node $node_name to trigger recreation..."
    if [[ "$DRY_RUN" == "true" ]]; then
      info "[DRY-RUN] kubectl delete node $node_name"
    else
      local instance_zone
      instance_zone=$(kubectl get node "$node_name" \
        -o jsonpath='{.metadata.labels.topology\.kubernetes\.io/zone}' 2>/dev/null || \
        kubectl get node "$node_name" \
        -o jsonpath='{.metadata.labels.failure-domain\.beta\.kubernetes\.io/zone}' 2>/dev/null)

      # Delete the instance from the managed instance group
      gcloud compute instances delete "$node_name" \
        --zone="$instance_zone" \
        --project="$PROJECT_ID" \
        --quiet 2>/dev/null || {
          warn "Could not delete instance directly. The node pool autoscaler should handle it."
        }

      # Wait for replacement node
      info "Waiting for replacement node..."
      local wait_count=0
      while [[ $wait_count -lt 40 ]]; do
        sleep 15
        wait_count=$((wait_count + 1))
        local current_count
        current_count=$(kubectl get nodes -l "cloud.google.com/gke-nodepool=$pool_name" \
          --no-headers 2>/dev/null | grep " Ready " | wc -l | tr -d ' ')

        if [[ "$current_count" -ge "$total" ]]; then
          success "Replacement node is Ready (${current_count}/${total} nodes)"
          break
        fi
        info "Waiting for replacement... ($current_count/$total ready, ${wait_count}/40)"
      done
    fi
  done

  success "Rolling restart of pool '$pool_name' complete"
}

# --------------------------------------------------
# Main: Process each pool
# --------------------------------------------------
PATCH_MODE="${PATCH_MODE:-image}"  # image or rolling

POOL_INDEX=0
POOL_TOTAL=$(echo "$POOLS_TO_PATCH" | wc -l | tr -d ' ')

for POOL in $POOLS_TO_PATCH; do
  POOL_INDEX=$((POOL_INDEX + 1))
  info ""
  info "============================================"
  info "Pool $POOL_INDEX/$POOL_TOTAL: $POOL"
  info "============================================"

  # Pre-patch snapshot
  info "Capturing pre-patch node state..."
  kubectl get nodes -l "cloud.google.com/gke-nodepool=$POOL" -o wide 2>/dev/null || true

  case "$PATCH_MODE" in
    image)
      patch_node_pool_image "$POOL"
      ;;
    rolling)
      rolling_restart_pool "$POOL"
      ;;
    *)
      error "Unknown PATCH_MODE: $PATCH_MODE (expected 'image' or 'rolling')"
      exit 1
      ;;
  esac

  # Post-patch snapshot
  info "Post-patch node state:"
  kubectl get nodes -l "cloud.google.com/gke-nodepool=$POOL" -o wide 2>/dev/null || true
done

# --------------------------------------------------
# Final summary
# --------------------------------------------------
info ""
info "============================================"
info "Node Patching Summary"
info "============================================"
info "Environment:  $ENVIRONMENT"
info "Cluster:      $CLUSTER_NAME"
info "Pools:        $(echo "$POOLS_TO_PATCH" | tr '\n' ', ')"
info "Patch Mode:   $PATCH_MODE"
info "Dry Run:      $DRY_RUN"
info "============================================"

if [[ "$DRY_RUN" == "true" ]]; then
  info ""
  info "This was a dry run. No changes were made."
  info "Remove --dry-run to perform the actual patching."
else
  info ""
  info "Final cluster node status:"
  kubectl get nodes -o wide 2>/dev/null || true

  info ""
  info "Checking for any pods not in Running/Completed state..."
  PROBLEM_PODS=$(kubectl get pods --all-namespaces --no-headers 2>/dev/null | \
    grep -v "Running\|Completed" | head -20 || true)
  if [[ -n "$PROBLEM_PODS" ]]; then
    warn "Some pods may need attention:"
    echo "$PROBLEM_PODS"
  else
    success "All pods are in healthy state"
  fi

  success ""
  success "Node patching completed!"
fi
