#!/bin/bash
set -euo pipefail

echo "=== Terraform GKE Project - Setup Script ==="
echo ""

# Detect OS
OS=$(uname -s | tr '[:upper:]' '[:lower:]')
ARCH=$(uname -m)

echo "Detected: OS=$OS ARCH=$ARCH"
echo ""

# Check and install Google Cloud SDK
if command -v gcloud &> /dev/null; then
    echo "[OK] gcloud: $(gcloud version 2>/dev/null | head -1)"
else
    echo "[INSTALL] Google Cloud SDK..."
    if [ "$OS" = "darwin" ]; then
        brew install google-cloud-sdk
    elif [ "$OS" = "linux" ]; then
        curl https://sdk.cloud.google.com | bash
        exec -l $SHELL
    fi
fi

# Check and install Terraform
if command -v terraform &> /dev/null; then
    echo "[OK] Terraform: $(terraform version -json | grep -o '"terraform_version":"[^"]*"' | cut -d'"' -f4)"
else
    echo "[INSTALL] Terraform..."
    if [ "$OS" = "darwin" ]; then
        brew tap hashicorp/tap
        brew install hashicorp/tap/terraform
    elif [ "$OS" = "linux" ]; then
        wget -O- https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
        echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
        sudo apt update && sudo apt install terraform
    fi
fi

# Check and install kubectl
if command -v kubectl &> /dev/null; then
    echo "[OK] kubectl: $(kubectl version --client --short 2>/dev/null || kubectl version --client -o json | grep -o '"gitVersion":"[^"]*"' | cut -d'"' -f4)"
else
    echo "[INSTALL] kubectl..."
    if [ "$OS" = "darwin" ]; then
        brew install kubernetes-cli
    elif [ "$OS" = "linux" ]; then
        curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
        sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl
        rm kubectl
    fi
fi

# Check and install Helm
if command -v helm &> /dev/null; then
    echo "[OK] Helm: $(helm version --short)"
else
    echo "[INSTALL] Helm..."
    if [ "$OS" = "darwin" ]; then
        brew install helm
    elif [ "$OS" = "linux" ]; then
        curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
    fi
fi

# Install gke-gcloud-auth-plugin
if gcloud components list --filter="id:gke-gcloud-auth-plugin" --format="value(state.name)" 2>/dev/null | grep -q "Installed"; then
    echo "[OK] gke-gcloud-auth-plugin: installed"
else
    echo "[INSTALL] gke-gcloud-auth-plugin..."
    gcloud components install gke-gcloud-auth-plugin 2>/dev/null || \
        sudo apt-get install google-cloud-cli-gke-gcloud-auth-plugin 2>/dev/null || \
        echo "[WARN] Install manually: gcloud components install gke-gcloud-auth-plugin"
fi

# Optional tools
echo ""
echo "=== Optional Tools ==="

for tool in tflint tfsec checkov infracost pre-commit; do
    if command -v $tool &> /dev/null; then
        echo "[OK] $tool"
    else
        echo "[SKIP] $tool - not installed"
    fi
done

echo ""
echo "=== Setup Complete ==="
echo ""
echo "Next steps:"
echo "  1. gcloud auth login                                    # Authenticate"
echo "  2. gcloud config set project YOUR_PROJECT_ID            # Set project"
echo "  3. gcloud auth application-default login                # App default creds"
echo "  4. cd terraform/bootstrap                               # Bootstrap state"
echo "  5. terraform init && terraform apply -var='project_id=YOUR_PROJECT_ID'"
echo "  6. cd ../environments/dev                               # Deploy dev"
echo "  7. terraform init && terraform apply                    # Deploy!"
