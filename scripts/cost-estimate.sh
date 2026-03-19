#!/bin/bash
set -euo pipefail

echo "=== Terraform GKE Project - Cost Estimates ==="
ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)

if ! command -v infracost &> /dev/null; then
    echo "Error: infracost is not installed."
    echo "Install: brew install infracost && infracost auth login"
    exit 1
fi

for env in dev staging prod; do
    echo ""
    echo "=========================================="
    echo "  Environment: $env"
    echo "=========================================="
    infracost breakdown --path "$ROOT_DIR/terraform/environments/$env" \
        --format table \
        --show-skipped 2>/dev/null || echo "  [WARN] Could not estimate for $env (run terraform init first)"
done

echo ""
echo "=== Cost Comparison ==="
infracost diff \
    --path "$ROOT_DIR/terraform/environments/dev" \
    --compare-to "$ROOT_DIR/terraform/environments/prod" \
    --format table 2>/dev/null || echo "[SKIP] Diff comparison requires initialized environments"
