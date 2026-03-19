#!/bin/bash
########################################
# GKE Cluster Upgrade Script
# Usage: ./scripts/upgrade-cluster.sh <environment> [target-version] [--dry-run]
#
# Safely upgrades a GKE cluster's control plane and node pools.
#
# Features:
#   - Pre-upgrade checks (PDB validation, node health, pending pods)
#   - Check available GKE versions via gcloud
#   - Backup current state
#   - Upgrade control plane (master) first
#   - Upgrade node pools one at a time (surge upgrade)
#   - Post-upgrade validation (node ready, pods running, endpoints healthy)
#   - Rollback guidance if issues
#   - Support for --dry-run flag
#   - Release channel awareness (RAPID, REGULAR, STABLE)
########################################

set -euo pipefail

# --------------------------------------------------
# Color output helpers
# --------------------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
success() { echo -e "${GREEN}[SUCCESS]${NC} $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}    $*"; }
error()   { echo -e "${RED}[ERROR]${NC}   $*"; }

# --------------------------------------------------
# Parse arguments
# --------------------------------------------------
ENVIRONMENT="${1:-}"
TARGET_VERSION="${2:-}"
DRY_RUN=false

for arg in "$@"; do
  if [[ "$arg" == "--dry-run" ]]; then
    DRY_RUN=true
    # If --dry-run was passed as the second positional arg, clear TARGET_VERSION
    if [[ "$TARGET_VERSION" == "--dry-run" ]]; then
      TARGET_VERSION=""
    fi
  fi
done

if [[ -z "$ENVIRONMENT" ]]; then
  error "Usage: $0 <environment> [target-version] [--dry-run]"
  error "  environment:    dev | staging | prod"
  error "  target-version: e.g. 1.29.1-gke.1589000 (optional, auto-detects latest if omitted)"
  error "  --dry-run:      show what would happen without making changes"
  exit 1
fi

# --------------------------------------------------
# Configuration per environment
# --------------------------------------------------
PROJECT_ID="${GCP_PROJECT_ID:-}"
REGION="${GCP_REGION:-us-central1}"
CLUSTER_NAME="${CLUSTER_PREFIX:-myapp}-${ENVIRONMENT}"

case "$ENVIRONMENT" in
  dev)
    RELEASE_CHANNEL="REGULAR"
    UPGRADE_TIMEOUT=1800
    ;;
  staging)
    RELEASE_CHANNEL="REGULAR"
    UPGRADE_TIMEOUT=2400
    ;;
  prod)
    RELEASE_CHANNEL="STABLE"
    UPGRADE_TIMEOUT=3600
    ;;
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
info "GKE Cluster Upgrade"
info "============================================"
info "Environment:     $ENVIRONMENT"
info "Cluster:         $CLUSTER_NAME"
info "Project:         $PROJECT_ID"
info "Region:          $REGION"
info "Release Channel: $RELEASE_CHANNEL"
info "Dry Run:         $DRY_RUN"
info "============================================"

# --------------------------------------------------
# Helper: run or simulate a command
# --------------------------------------------------
run_cmd() {
  if [[ "$DRY_RUN" == "true" ]]; then
    info "[DRY-RUN] Would execute: $*"
  else
    "$@"
  fi
}

# --------------------------------------------------
# Step 1: Authenticate and verify cluster access
# --------------------------------------------------
info ""
info ">>> Step 1: Verifying cluster access"

gcloud container clusters get-credentials "$CLUSTER_NAME" \
  --region "$REGION" \
  --project "$PROJECT_ID" 2>/dev/null

CURRENT_VERSION=$(gcloud container clusters describe "$CLUSTER_NAME" \
  --region "$REGION" \
  --project "$PROJECT_ID" \
  --format="value(currentMasterVersion)" 2>/dev/null)

CURRENT_CHANNEL=$(gcloud container clusters describe "$CLUSTER_NAME" \
  --region "$REGION" \
  --project "$PROJECT_ID" \
  --format="value(releaseChannel.channel)" 2>/dev/null || echo "UNSPECIFIED")

info "Current master version: $CURRENT_VERSION"
info "Current release channel: $CURRENT_CHANNEL"

# --------------------------------------------------
# Step 2: Check available versions
# --------------------------------------------------
info ""
info ">>> Step 2: Checking available GKE versions"

AVAILABLE_VERSIONS=$(gcloud container get-server-config \
  --region "$REGION" \
  --project "$PROJECT_ID" \
  --format="yaml(channels)" 2>/dev/null)

info "Available versions for $RELEASE_CHANNEL channel:"
gcloud container get-server-config \
  --region "$REGION" \
  --project "$PROJECT_ID" \
  --flatten="channels" \
  --filter="channels.channel=$RELEASE_CHANNEL" \
  --format="table(channels.channel,channels.validVersions)" 2>/dev/null || \
  warn "Could not fetch channel versions. Listing default valid versions."

if [[ -z "$TARGET_VERSION" ]]; then
  # Auto-detect the latest valid version for the channel
  TARGET_VERSION=$(gcloud container get-server-config \
    --region "$REGION" \
    --project "$PROJECT_ID" \
    --flatten="channels" \
    --filter="channels.channel=$RELEASE_CHANNEL" \
    --format="value(channels.defaultVersion)" 2>/dev/null | head -1)

  if [[ -z "$TARGET_VERSION" ]]; then
    error "Could not auto-detect target version. Please provide one explicitly."
    exit 1
  fi
  info "Auto-detected target version: $TARGET_VERSION"
fi

if [[ "$CURRENT_VERSION" == "$TARGET_VERSION" ]]; then
  success "Cluster is already at version $TARGET_VERSION. No upgrade needed."
  exit 0
fi

info "Upgrade path: $CURRENT_VERSION -> $TARGET_VERSION"

# --------------------------------------------------
# Step 3: Pre-upgrade checks
# --------------------------------------------------
info ""
info ">>> Step 3: Running pre-upgrade checks"

CHECKS_PASSED=true

# 3a: Node health
info "Checking node health..."
UNREADY_NODES=$(kubectl get nodes --no-headers 2>/dev/null | grep -v " Ready " || true)
if [[ -n "$UNREADY_NODES" ]]; then
  warn "Some nodes are not Ready:"
  echo "$UNREADY_NODES"
  CHECKS_PASSED=false
else
  success "All nodes are Ready"
fi

# 3b: Pending pods
info "Checking for pending pods..."
PENDING_PODS=$(kubectl get pods --all-namespaces --field-selector=status.phase=Pending --no-headers 2>/dev/null || true)
if [[ -n "$PENDING_PODS" ]]; then
  PENDING_COUNT=$(echo "$PENDING_PODS" | wc -l | tr -d ' ')
  warn "$PENDING_COUNT pod(s) in Pending state:"
  echo "$PENDING_PODS" | head -10
else
  success "No pending pods"
fi

# 3c: PodDisruptionBudgets
info "Checking PodDisruptionBudgets..."
PDBS=$(kubectl get pdb --all-namespaces --no-headers 2>/dev/null || true)
if [[ -n "$PDBS" ]]; then
  info "Found PodDisruptionBudgets:"
  kubectl get pdb --all-namespaces 2>/dev/null
  # Check for PDBs that might block drains
  BLOCKING_PDBS=$(kubectl get pdb --all-namespaces -o json 2>/dev/null | \
    python3 -c "
import json, sys
data = json.load(sys.stdin)
for item in data.get('items', []):
    status = item.get('status', {})
    allowed = status.get('disruptionsAllowed', 0)
    name = item['metadata']['name']
    ns = item['metadata']['namespace']
    if allowed == 0:
        print(f'  {ns}/{name} - disruptionsAllowed=0 (WILL BLOCK DRAIN)')
" 2>/dev/null || true)
  if [[ -n "$BLOCKING_PDBS" ]]; then
    warn "The following PDBs may block node drains:"
    echo "$BLOCKING_PDBS"
    CHECKS_PASSED=false
  fi
else
  info "No PodDisruptionBudgets found"
fi

# 3d: Deprecated API usage
info "Checking for deprecated API usage..."
DEPRECATED_APIS=$(kubectl get --raw /metrics 2>/dev/null | \
  grep -i "apiserver_requested_deprecated_apis" | head -5 || true)
if [[ -n "$DEPRECATED_APIS" ]]; then
  warn "Deprecated API usage detected. Review before upgrading:"
  echo "$DEPRECATED_APIS" | head -10
else
  success "No deprecated API usage detected via metrics"
fi

# 3e: Cluster health
info "Checking cluster component health..."
COMPONENT_STATUS=$(kubectl get componentstatuses --no-headers 2>/dev/null || true)
if [[ -n "$COMPONENT_STATUS" ]]; then
  UNHEALTHY=$(echo "$COMPONENT_STATUS" | grep -v "Healthy" || true)
  if [[ -n "$UNHEALTHY" ]]; then
    warn "Unhealthy cluster components:"
    echo "$UNHEALTHY"
    CHECKS_PASSED=false
  else
    success "All cluster components healthy"
  fi
fi

# 3f: Running jobs
info "Checking for running jobs..."
RUNNING_JOBS=$(kubectl get jobs --all-namespaces --no-headers 2>/dev/null | \
  awk '$3 !~ /^[0-9]+\/[0-9]+$/ || $3 == "0/1"' | head -10 || true)
if [[ -n "$RUNNING_JOBS" ]]; then
  warn "Active jobs found (may be disrupted during upgrade):"
  echo "$RUNNING_JOBS"
fi

if [[ "$CHECKS_PASSED" == "false" ]]; then
  warn ""
  warn "Some pre-upgrade checks raised warnings."
  if [[ "$ENVIRONMENT" == "prod" ]]; then
    error "Aborting prod upgrade due to failed pre-checks. Fix issues and retry."
    error "Use --dry-run to preview or set FORCE_UPGRADE=true to override."
    if [[ "${FORCE_UPGRADE:-false}" != "true" ]]; then
      exit 1
    fi
  else
    warn "Proceeding for $ENVIRONMENT environment despite warnings."
  fi
fi

# --------------------------------------------------
# Step 4: Backup current state
# --------------------------------------------------
info ""
info ">>> Step 4: Backing up current cluster state"

BACKUP_DIR="/tmp/gke-upgrade-backup-${CLUSTER_NAME}-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP_DIR"

info "Saving cluster description..."
gcloud container clusters describe "$CLUSTER_NAME" \
  --region "$REGION" \
  --project "$PROJECT_ID" \
  --format=yaml > "$BACKUP_DIR/cluster-describe.yaml" 2>/dev/null || warn "Failed to save cluster description"

info "Saving node pool configurations..."
gcloud container node-pools list \
  --cluster "$CLUSTER_NAME" \
  --region "$REGION" \
  --project "$PROJECT_ID" \
  --format=yaml > "$BACKUP_DIR/node-pools.yaml" 2>/dev/null || warn "Failed to save node pools"

info "Saving all PDBs..."
kubectl get pdb --all-namespaces -o yaml > "$BACKUP_DIR/pdbs.yaml" 2>/dev/null || warn "Failed to save PDBs"

info "Saving all deployments..."
kubectl get deployments --all-namespaces -o yaml > "$BACKUP_DIR/deployments.yaml" 2>/dev/null || warn "Failed to save deployments"

info "Saving all daemonsets..."
kubectl get daemonsets --all-namespaces -o yaml > "$BACKUP_DIR/daemonsets.yaml" 2>/dev/null || warn "Failed to save daemonsets"

success "Backup saved to: $BACKUP_DIR"

# --------------------------------------------------
# Step 5: Upgrade control plane (master)
# --------------------------------------------------
info ""
info ">>> Step 5: Upgrading control plane to $TARGET_VERSION"

if [[ "$DRY_RUN" == "true" ]]; then
  info "[DRY-RUN] Would upgrade master: gcloud container clusters upgrade $CLUSTER_NAME --master --cluster-version=$TARGET_VERSION"
else
  info "Starting control plane upgrade. This typically takes 10-30 minutes..."
  info "You can monitor progress in the GCP Console: https://console.cloud.google.com/kubernetes/clusters/details/$REGION/$CLUSTER_NAME?project=$PROJECT_ID"

  gcloud container clusters upgrade "$CLUSTER_NAME" \
    --region "$REGION" \
    --project "$PROJECT_ID" \
    --master \
    --cluster-version="$TARGET_VERSION" \
    --quiet

  success "Control plane upgraded to $TARGET_VERSION"
fi

# Verify control plane version
if [[ "$DRY_RUN" != "true" ]]; then
  NEW_MASTER_VERSION=$(gcloud container clusters describe "$CLUSTER_NAME" \
    --region "$REGION" \
    --project "$PROJECT_ID" \
    --format="value(currentMasterVersion)" 2>/dev/null)
  info "Verified master version: $NEW_MASTER_VERSION"
fi

# --------------------------------------------------
# Step 6: Upgrade node pools one at a time
# --------------------------------------------------
info ""
info ">>> Step 6: Upgrading node pools"

NODE_POOLS=$(gcloud container node-pools list \
  --cluster "$CLUSTER_NAME" \
  --region "$REGION" \
  --project "$PROJECT_ID" \
  --format="value(name)" 2>/dev/null)

POOL_INDEX=0
POOL_TOTAL=$(echo "$NODE_POOLS" | wc -l | tr -d ' ')

for POOL_NAME in $NODE_POOLS; do
  POOL_INDEX=$((POOL_INDEX + 1))
  info ""
  info "--- Node pool $POOL_INDEX/$POOL_TOTAL: $POOL_NAME ---"

  POOL_VERSION=$(gcloud container node-pools describe "$POOL_NAME" \
    --cluster "$CLUSTER_NAME" \
    --region "$REGION" \
    --project "$PROJECT_ID" \
    --format="value(version)" 2>/dev/null)

  if [[ "$POOL_VERSION" == "$TARGET_VERSION" ]]; then
    success "Node pool '$POOL_NAME' is already at $TARGET_VERSION. Skipping."
    continue
  fi

  info "Current version: $POOL_VERSION -> Target: $TARGET_VERSION"

  # Get pool size for ETA estimate
  POOL_SIZE=$(gcloud container node-pools describe "$POOL_NAME" \
    --cluster "$CLUSTER_NAME" \
    --region "$REGION" \
    --project "$PROJECT_ID" \
    --format="value(initialNodeCount)" 2>/dev/null || echo "unknown")
  info "Pool size: $POOL_SIZE nodes (estimated upgrade time: ~${POOL_SIZE:-5} minutes per node)"

  if [[ "$DRY_RUN" == "true" ]]; then
    info "[DRY-RUN] Would upgrade node pool '$POOL_NAME': gcloud container clusters upgrade $CLUSTER_NAME --node-pool=$POOL_NAME"
  else
    info "Upgrading node pool '$POOL_NAME'..."

    gcloud container clusters upgrade "$CLUSTER_NAME" \
      --region "$REGION" \
      --project "$PROJECT_ID" \
      --node-pool="$POOL_NAME" \
      --quiet

    success "Node pool '$POOL_NAME' upgraded"

    # Post-pool health check
    info "Waiting for nodes to become Ready..."
    sleep 10

    POOL_NODES_READY=true
    for i in $(seq 1 30); do
      UNREADY=$(kubectl get nodes -l "cloud.google.com/gke-nodepool=$POOL_NAME" \
        --no-headers 2>/dev/null | grep -v " Ready " || true)
      if [[ -z "$UNREADY" ]]; then
        success "All nodes in pool '$POOL_NAME' are Ready"
        POOL_NODES_READY=true
        break
      fi
      info "Waiting for nodes to be Ready... ($i/30)"
      sleep 20
    done

    if [[ "$POOL_NODES_READY" != "true" ]]; then
      warn "Some nodes in pool '$POOL_NAME' are still not Ready after waiting."
      warn "Check: kubectl get nodes -l cloud.google.com/gke-nodepool=$POOL_NAME"
    fi
  fi
done

# --------------------------------------------------
# Step 7: Post-upgrade validation
# --------------------------------------------------
info ""
info ">>> Step 7: Post-upgrade validation"

if [[ "$DRY_RUN" == "true" ]]; then
  info "[DRY-RUN] Would perform post-upgrade validation checks"
else
  # 7a: Node status
  info "Checking node status..."
  kubectl get nodes -o wide
  UNREADY_AFTER=$(kubectl get nodes --no-headers 2>/dev/null | grep -v " Ready " || true)
  if [[ -n "$UNREADY_AFTER" ]]; then
    warn "Some nodes are not Ready after upgrade:"
    echo "$UNREADY_AFTER"
  else
    success "All nodes are Ready"
  fi

  # 7b: System pods
  info "Checking system pod status..."
  FAILED_SYSTEM_PODS=$(kubectl get pods -n kube-system --no-headers 2>/dev/null | \
    grep -v "Running\|Completed" || true)
  if [[ -n "$FAILED_SYSTEM_PODS" ]]; then
    warn "Some kube-system pods are not running:"
    echo "$FAILED_SYSTEM_PODS"
  else
    success "All kube-system pods are running"
  fi

  # 7c: All namespaces pod check
  info "Checking for crashed pods across all namespaces..."
  CRASHED_PODS=$(kubectl get pods --all-namespaces --no-headers 2>/dev/null | \
    grep -E "CrashLoopBackOff|Error|ImagePullBackOff" | head -20 || true)
  if [[ -n "$CRASHED_PODS" ]]; then
    warn "Pods in error state:"
    echo "$CRASHED_PODS"
  else
    success "No crashed pods detected"
  fi

  # 7d: Endpoints
  info "Checking critical service endpoints..."
  for NS_SVC in "kube-system/kube-dns" "ingress-nginx/ingress-nginx-controller"; do
    NS="${NS_SVC%%/*}"
    SVC="${NS_SVC##*/}"
    ENDPOINTS=$(kubectl get endpoints "$SVC" -n "$NS" --no-headers 2>/dev/null || true)
    if [[ -n "$ENDPOINTS" && ! "$ENDPOINTS" =~ "<none>" ]]; then
      success "Service $NS/$SVC has endpoints"
    else
      warn "Service $NS/$SVC may be missing endpoints"
    fi
  done

  # 7e: Final version check
  info ""
  info "Final cluster state:"
  gcloud container clusters describe "$CLUSTER_NAME" \
    --region "$REGION" \
    --project "$PROJECT_ID" \
    --format="table(name,currentMasterVersion,status)" 2>/dev/null

  gcloud container node-pools list \
    --cluster "$CLUSTER_NAME" \
    --region "$REGION" \
    --project "$PROJECT_ID" \
    --format="table(name,version,status)" 2>/dev/null
fi

# --------------------------------------------------
# Summary and rollback guidance
# --------------------------------------------------
info ""
info "============================================"
info "Upgrade Summary"
info "============================================"
info "Environment:  $ENVIRONMENT"
info "Cluster:      $CLUSTER_NAME"
info "From Version: $CURRENT_VERSION"
info "To Version:   $TARGET_VERSION"
info "Dry Run:      $DRY_RUN"
info "Backup:       $BACKUP_DIR"
info "============================================"

if [[ "$DRY_RUN" == "true" ]]; then
  info ""
  info "This was a dry run. No changes were made."
  info "Remove --dry-run to perform the actual upgrade."
else
  success ""
  success "Upgrade completed!"
fi

info ""
info ">>> Rollback Guidance (if issues arise)"
info ""
info "GKE does NOT support downgrading the control plane version."
info "If you encounter issues after upgrading:"
info ""
info "  1. Check pod logs:  kubectl logs -n <namespace> <pod>"
info "  2. Check events:    kubectl get events --sort-by=.lastTimestamp -A"
info "  3. Node pool rollback (downgrade node version):"
info "     gcloud container clusters upgrade $CLUSTER_NAME \\"
info "       --region $REGION --node-pool=<pool-name> \\"
info "       --cluster-version=$CURRENT_VERSION"
info ""
info "  4. For critical issues, create a new cluster at the old version"
info "     and migrate workloads using the backup at: $BACKUP_DIR"
info ""
info "  5. Contact GCP support for P1 issues:"
info "     https://cloud.google.com/support/docs/customer-care-procedures"
