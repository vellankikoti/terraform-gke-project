#!/bin/bash
set -euo pipefail

echo "=== Terraform GKE Project - Full Validation ==="
ERRORS=0
ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)

echo ""
echo "--- Formatting Check ---"
if terraform fmt -check -recursive "$ROOT_DIR/terraform"; then
    echo "[PASS] All files formatted correctly"
else
    echo "[FAIL] Some files need formatting. Run: terraform fmt -recursive terraform/"
    ERRORS=$((ERRORS + 1))
fi

echo ""
echo "--- Validation ---"
for env in dev staging prod; do
    echo "Validating $env..."
    if (cd "$ROOT_DIR/terraform/environments/$env" && terraform validate 2>/dev/null); then
        echo "  [PASS] $env"
    else
        echo "  [FAIL] $env"
        ERRORS=$((ERRORS + 1))
    fi
done

echo ""
echo "--- Linting ---"
if command -v tflint &> /dev/null; then
    for env in dev staging prod; do
        echo "Linting $env..."
        if (cd "$ROOT_DIR/terraform/environments/$env" && tflint 2>/dev/null); then
            echo "  [PASS] $env"
        else
            echo "  [WARN] $env - tflint issues found"
        fi
    done
else
    echo "[SKIP] tflint not installed"
fi

echo ""
echo "--- Security Scan ---"
if command -v tfsec &> /dev/null; then
    tfsec "$ROOT_DIR/terraform" --minimum-severity HIGH || ERRORS=$((ERRORS + 1))
else
    echo "[SKIP] tfsec not installed"
fi

echo ""
if [ $ERRORS -eq 0 ]; then
    echo "=== All checks passed ==="
else
    echo "=== $ERRORS check(s) failed ==="
    exit 1
fi
