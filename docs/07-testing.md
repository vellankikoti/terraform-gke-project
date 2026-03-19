# Testing Strategies for Terraform on GCP

## Table of Contents
1. [The Testing Pyramid for Infrastructure](#the-testing-pyramid-for-infrastructure)
2. [Static Analysis and Linting](#static-analysis-and-linting)
3. [Unit Testing with Terraform](#unit-testing-with-terraform)
4. [Integration Testing with Terratest](#integration-testing-with-terratest)
5. [Contract Testing](#contract-testing)
6. [End-to-End Testing](#end-to-end-testing)
7. [Policy Testing with OPA / Sentinel](#policy-testing-with-opa--sentinel)
8. [CI/CD with GitHub Actions + Workload Identity Federation](#cicd-with-github-actions--workload-identity-federation)
9. [CI/CD with Cloud Build](#cicd-with-cloud-build)
10. [Test Infrastructure Management](#test-infrastructure-management)

---

## The Testing Pyramid for Infrastructure

```
                    /\
                   /  \
                  / E2E \          (Slow, expensive, high confidence)
                 /--------\
                / Contract  \
               /   Testing   \
              /--------------\
             / Integration    \
            /   (Terratest)    \
           /--------------------\
          /   Unit Testing       \
         /   (terraform test)     \
        /--------------------------\
       / Static Analysis & Linting  \  (Fast, cheap, low confidence)
      /------------------------------\
```

Each layer catches different classes of bugs:

| Layer | What it catches | Speed | Cost |
|-------|----------------|-------|------|
| Static analysis | Syntax errors, formatting, known anti-patterns | Seconds | Free |
| Unit tests | Logic errors in variables, locals, conditionals | Seconds | Free |
| Integration tests | API errors, wrong resource configurations | Minutes | $$ |
| Contract tests | Module interface violations | Seconds | Free |
| E2E tests | Full system failures, networking issues | 30+ min | $$$ |

---

## Static Analysis and Linting

### terraform fmt

```bash
# Check formatting (CI-friendly, returns non-zero on diff)
terraform fmt -check -recursive

# Fix formatting
terraform fmt -recursive
```

### terraform validate

```bash
# Validate configuration syntax and internal consistency
cd terraform/environments/dev
terraform init -backend=false
terraform validate
```

### tflint

TFLint catches provider-specific issues that `terraform validate` misses:

```hcl
# .tflint.hcl
config {
  format = "compact"
  module = true
}

plugin "google" {
  enabled = true
  version = "0.27.0"
  source  = "github.com/terraform-linters/tflint-ruleset-google"
}

plugin "terraform" {
  enabled = true
  version = "0.5.0"
  source  = "github.com/terraform-linters/tflint-ruleset-terraform"
  preset  = "recommended"
}

# Custom rules
rule "terraform_naming_convention" {
  enabled = true
  format  = "snake_case"
}

rule "terraform_documented_variables" {
  enabled = true
}

rule "terraform_documented_outputs" {
  enabled = true
}
```

```bash
# Run tflint
tflint --init
tflint --recursive
```

### tfsec / Trivy

Security scanning for Terraform configurations:

```bash
# tfsec (now part of Trivy)
trivy config terraform/

# Example findings:
# CRITICAL: google_container_cluster.primary
#   - Cluster does not have workload identity enabled
#   - Rule: google-gke-use-workload-identity
#
# HIGH: google_container_node_pool.general
#   - Node pool does not have secure boot enabled
#   - Rule: google-gke-node-pool-uses-shielded-nodes
```

### checkov

```bash
# Run checkov on Terraform files
checkov -d terraform/ --framework terraform

# Skip specific checks
checkov -d terraform/ --skip-check CKV_GCP_24,CKV_GCP_25
```

### Pre-commit Configuration

```yaml
# .pre-commit-config.yaml
repos:
  - repo: https://github.com/antonbabenko/pre-commit-terraform
    rev: v1.86.0
    hooks:
      - id: terraform_fmt
      - id: terraform_validate
      - id: terraform_tflint
        args:
          - --args=--config=__GIT_WORKING_DIR__/.tflint.hcl
      - id: terraform_trivy
      - id: terraform_docs
        args:
          - --hook-config=--path-to-file=README.md
          - --hook-config=--add-to-existing-file=true

  - repo: https://github.com/pre-commit/pre-commit-hooks
    rev: v4.5.0
    hooks:
      - id: trailing-whitespace
      - id: end-of-file-fixer
      - id: check-merge-conflict
      - id: detect-private-key
```

---

## Unit Testing with Terraform

### terraform test (Built-in, Terraform 1.6+)

Terraform's built-in testing framework allows testing without creating real resources:

```hcl
# tests/vpc_test.tftest.hcl

# Variables for the test
variables {
  project_id  = "test-project"
  region      = "us-central1"
  environment = "test"
  subnet_cidr = "10.0.0.0/20"
  pod_cidr    = "10.4.0.0/14"
  service_cidr = "10.8.0.0/20"
}

# Test: VPC naming follows convention
run "vpc_naming" {
  command = plan

  assert {
    condition     = google_compute_network.main.name == "test-project-test-vpc"
    error_message = "VPC name should follow {project}-{env}-vpc convention"
  }
}

# Test: Subnet has correct CIDR
run "subnet_cidr" {
  command = plan

  assert {
    condition     = google_compute_subnetwork.gke.ip_cidr_range == "10.0.0.0/20"
    error_message = "Subnet CIDR should be 10.0.0.0/20"
  }
}

# Test: Private Google access is enabled
run "private_google_access" {
  command = plan

  assert {
    condition     = google_compute_subnetwork.gke.private_ip_google_access == true
    error_message = "Private Google access must be enabled for GKE"
  }
}

# Test: Secondary ranges exist for pods and services
run "secondary_ranges" {
  command = plan

  assert {
    condition     = length(google_compute_subnetwork.gke.secondary_ip_range) == 2
    error_message = "Subnet must have 2 secondary ranges (pods and services)"
  }
}
```

```hcl
# tests/gke_test.tftest.hcl

variables {
  project_id    = "test-project"
  region        = "us-central1"
  environment   = "prod"
  cluster_name  = "test-cluster"
}

# Test: Production cluster uses REGULAR release channel
run "release_channel" {
  command = plan

  assert {
    condition     = google_container_cluster.primary.release_channel[0].channel == "REGULAR"
    error_message = "Production clusters must use REGULAR release channel"
  }
}

# Test: Workload Identity is enabled
run "workload_identity" {
  command = plan

  assert {
    condition = (
      google_container_cluster.primary.workload_identity_config[0].workload_pool ==
      "test-project.svc.id.goog"
    )
    error_message = "Workload Identity must be enabled"
  }
}

# Test: Deletion protection for prod
run "deletion_protection" {
  command = plan

  assert {
    condition     = google_container_cluster.primary.deletion_protection == true
    error_message = "Production clusters must have deletion protection enabled"
  }
}
```

Running tests:

```bash
# Run all tests
terraform test

# Run specific test file
terraform test -filter=tests/vpc_test.tftest.hcl

# Verbose output
terraform test -verbose
```

### Testing Variable Validation

```hcl
# tests/variable_validation_test.tftest.hcl

# Test: Invalid environment is rejected
run "invalid_environment" {
  command = plan

  variables {
    environment = "invalid"
  }

  expect_failures = [
    var.environment,
  ]
}

# Test: Invalid machine type is rejected
run "invalid_machine_type" {
  command = plan

  variables {
    machine_type = "invalid-type"
  }

  expect_failures = [
    var.machine_type,
  ]
}

# Test: Disk size too small is rejected
run "disk_too_small" {
  command = plan

  variables {
    disk_size_gb = 10
  }

  expect_failures = [
    var.disk_size_gb,
  ]
}
```

---

## Integration Testing with Terratest

Terratest creates real infrastructure, validates it, and tears it down.

### Basic GKE Test

```go
// test/gke_test.go
package test

import (
    "fmt"
    "testing"
    "time"

    "github.com/gruntwork-io/terratest/modules/gcp"
    "github.com/gruntwork-io/terratest/modules/k8s"
    "github.com/gruntwork-io/terratest/modules/terraform"
    "github.com/stretchr/testify/assert"
    "github.com/stretchr/testify/require"
)

func TestGKECluster(t *testing.T) {
    t.Parallel()

    projectID := gcp.GetGoogleProjectIDFromEnvVar(t)
    region := "us-central1"
    uniqueID := fmt.Sprintf("test-%d", time.Now().Unix())

    terraformOptions := terraform.WithDefaultRetryableErrors(t, &terraform.Options{
        TerraformDir: "../terraform/environments/dev",

        Vars: map[string]interface{}{
            "project_id":  projectID,
            "region":      region,
            "environment": "test",
            "cluster_name": uniqueID,
        },

        // Retry on transient GCP errors
        MaxRetries:         3,
        TimeBetweenRetries: 30 * time.Second,
    })

    // Clean up after test
    defer terraform.Destroy(t, terraformOptions)

    // Deploy infrastructure
    terraform.InitAndApply(t, terraformOptions)

    // Validate outputs
    clusterName := terraform.Output(t, terraformOptions, "cluster_name")
    assert.Contains(t, clusterName, uniqueID)

    clusterEndpoint := terraform.Output(t, terraformOptions, "cluster_endpoint")
    assert.NotEmpty(t, clusterEndpoint)

    // Get kubeconfig
    kubeconfigPath := fmt.Sprintf("/tmp/kubeconfig-%s", uniqueID)
    gcp.GetKubeConfig(t, projectID, region, clusterName, kubeconfigPath)

    // Test Kubernetes connectivity
    kubectlOptions := k8s.NewKubectlOptions("", kubeconfigPath, "default")

    // Verify nodes are ready
    nodes := k8s.GetNodes(t, kubectlOptions)
    require.GreaterOrEqual(t, len(nodes), 1, "Cluster should have at least 1 node")

    for _, node := range nodes {
        for _, condition := range node.Status.Conditions {
            if condition.Type == "Ready" {
                assert.Equal(t, "True", string(condition.Status),
                    fmt.Sprintf("Node %s should be ready", node.Name))
            }
        }
    }

    // Verify system namespaces exist
    namespaces := k8s.ListNamespaces(t, kubectlOptions)
    namespaceNames := make([]string, len(namespaces))
    for i, ns := range namespaces {
        namespaceNames[i] = ns.Name
    }
    assert.Contains(t, namespaceNames, "kube-system")
    assert.Contains(t, namespaceNames, "kube-public")
}
```

### Testing VPC Configuration

```go
func TestVPCConfiguration(t *testing.T) {
    t.Parallel()

    projectID := gcp.GetGoogleProjectIDFromEnvVar(t)

    terraformOptions := terraform.WithDefaultRetryableErrors(t, &terraform.Options{
        TerraformDir: "../terraform/modules/vpc",
        Vars: map[string]interface{}{
            "project_id":  projectID,
            "region":      "us-central1",
            "environment": "test",
            "subnet_cidr": "10.100.0.0/20",
            "pod_cidr":    "10.104.0.0/14",
            "service_cidr": "10.108.0.0/20",
        },
    })

    defer terraform.Destroy(t, terraformOptions)
    terraform.InitAndApply(t, terraformOptions)

    // Validate the VPC was created
    networkName := terraform.Output(t, terraformOptions, "network_name")
    network := gcp.GetNetwork(t, projectID, networkName)

    assert.False(t, network.AutoCreateSubnetworks,
        "VPC should not auto-create subnetworks")

    // Validate subnet
    subnetID := terraform.Output(t, terraformOptions, "subnet_id")
    assert.NotEmpty(t, subnetID)

    // Validate secondary ranges
    podRange := terraform.Output(t, terraformOptions, "pod_range_name")
    assert.Equal(t, "pods", podRange)

    serviceRange := terraform.Output(t, terraformOptions, "service_range_name")
    assert.Equal(t, "services", serviceRange)
}
```

### Testing Workload Identity

```go
func TestWorkloadIdentity(t *testing.T) {
    t.Parallel()

    projectID := gcp.GetGoogleProjectIDFromEnvVar(t)
    // ... setup ...

    defer terraform.Destroy(t, terraformOptions)
    terraform.InitAndApply(t, terraformOptions)

    // Deploy a test pod that uses Workload Identity
    testPodYaml := fmt.Sprintf(`
apiVersion: v1
kind: Pod
metadata:
  name: wi-test
  namespace: default
spec:
  serviceAccountName: test-sa
  containers:
  - name: test
    image: google/cloud-sdk:slim
    command: ["sleep", "300"]
`)

    k8s.KubectlApplyFromString(t, kubectlOptions, testPodYaml)
    defer k8s.KubectlDeleteFromString(t, kubectlOptions, testPodYaml)

    k8s.WaitUntilPodAvailable(t, kubectlOptions, "wi-test", 10, 30*time.Second)

    // Verify the pod can authenticate to GCP
    output, err := k8s.RunKubectlAndGetOutputE(t, kubectlOptions,
        "exec", "wi-test", "--",
        "gcloud", "auth", "list", "--format=value(account)")

    require.NoError(t, err)
    assert.Contains(t, output, "@", "Pod should have a GCP service account")
}
```

---

## Contract Testing

Contract tests validate module interfaces without creating resources:

```hcl
# tests/contract/vpc_contract_test.tftest.hcl

# Ensure the VPC module exposes all required outputs
run "vpc_outputs_exist" {
  command = plan

  module {
    source = "../../modules/vpc"
  }

  variables {
    project_id  = "test"
    region      = "us-central1"
    environment = "test"
  }

  # Verify all outputs that the GKE module depends on
  assert {
    condition     = output.network_id != null
    error_message = "VPC module must export network_id"
  }

  assert {
    condition     = output.subnet_id != null
    error_message = "VPC module must export subnet_id"
  }

  assert {
    condition     = output.pod_range_name != null
    error_message = "VPC module must export pod_range_name"
  }

  assert {
    condition     = output.service_range_name != null
    error_message = "VPC module must export service_range_name"
  }
}
```

---

## End-to-End Testing

```go
func TestFullStackDeployment(t *testing.T) {
    // This test deploys the full stack: VPC + GKE + addons
    // and validates that applications can be deployed and reached.
    t.Parallel()

    // ... setup ...

    defer terraform.Destroy(t, terraformOptions)
    terraform.InitAndApply(t, terraformOptions)

    // 1. Verify cluster is running
    // 2. Verify ingress controller is running
    // 3. Deploy a test application
    // 4. Create an Ingress for the test app
    // 5. Wait for the Load Balancer to be provisioned
    // 6. Make an HTTP request to the app
    // 7. Verify the response

    testAppYaml := `
apiVersion: apps/v1
kind: Deployment
metadata:
  name: e2e-test
  namespace: default
spec:
  replicas: 1
  selector:
    matchLabels:
      app: e2e-test
  template:
    metadata:
      labels:
        app: e2e-test
    spec:
      containers:
      - name: nginx
        image: nginx:1.25
        ports:
        - containerPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: e2e-test
  namespace: default
spec:
  selector:
    app: e2e-test
  ports:
  - port: 80
    targetPort: 80
  type: ClusterIP
`
    k8s.KubectlApplyFromString(t, kubectlOptions, testAppYaml)
    defer k8s.KubectlDeleteFromString(t, kubectlOptions, testAppYaml)

    k8s.WaitUntilDeploymentAvailable(t, kubectlOptions, "e2e-test", 10, 30*time.Second)

    // Verify the service is reachable from within the cluster
    output, err := k8s.RunKubectlAndGetOutputE(t, kubectlOptions,
        "run", "curl-test", "--rm", "-i", "--restart=Never",
        "--image=curlimages/curl", "--",
        "curl", "-s", "-o", "/dev/null", "-w", "%{http_code}",
        "http://e2e-test.default.svc.cluster.local")

    require.NoError(t, err)
    assert.Equal(t, "200", output)
}
```

---

## Policy Testing with OPA / Sentinel

### Open Policy Agent (OPA) with Conftest

```rego
# policy/gke.rego
package gke

# Deny clusters without Workload Identity
deny[msg] {
    resource := input.resource_changes[_]
    resource.type == "google_container_cluster"
    resource.change.after.workload_identity_config == null
    msg := sprintf("GKE cluster '%s' must enable Workload Identity", [resource.name])
}

# Deny clusters without private nodes
deny[msg] {
    resource := input.resource_changes[_]
    resource.type == "google_container_cluster"
    config := resource.change.after.private_cluster_config[0]
    config.enable_private_nodes != true
    msg := sprintf("GKE cluster '%s' must enable private nodes", [resource.name])
}

# Deny node pools without Shielded Nodes
deny[msg] {
    resource := input.resource_changes[_]
    resource.type == "google_container_node_pool"
    config := resource.change.after.node_config[0].shielded_instance_config[0]
    config.enable_secure_boot != true
    msg := sprintf("Node pool '%s' must enable Secure Boot", [resource.name])
}

# Enforce naming convention
deny[msg] {
    resource := input.resource_changes[_]
    resource.type == "google_container_cluster"
    name := resource.change.after.name
    not regex.match(`^[a-z]+-[a-z]+-gke$`, name)
    msg := sprintf("Cluster name '%s' must follow '{project}-{env}-gke' pattern", [name])
}
```

```bash
# Generate plan JSON and test with conftest
terraform plan -out=tfplan
terraform show -json tfplan > tfplan.json
conftest test tfplan.json --policy policy/
```

---

## CI/CD with GitHub Actions + Workload Identity Federation

```yaml
# .github/workflows/terraform.yml
name: Terraform CI/CD

on:
  pull_request:
    branches: [main]
    paths:
      - 'terraform/**'
  push:
    branches: [main]
    paths:
      - 'terraform/**'

env:
  TF_VERSION: '1.7.0'
  WORKLOAD_IDENTITY_PROVIDER: 'projects/123456/locations/global/workloadIdentityPools/github/providers/github'
  SERVICE_ACCOUNT: 'terraform-ci@my-project.iam.gserviceaccount.com'

jobs:
  lint:
    name: Lint & Validate
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - uses: hashicorp/setup-terraform@v3
        with:
          terraform_version: ${{ env.TF_VERSION }}

      - name: Terraform Format Check
        run: terraform fmt -check -recursive terraform/

      - name: Install tflint
        uses: terraform-linters/setup-tflint@v4

      - name: Run tflint
        run: |
          tflint --init
          tflint --recursive terraform/

      - name: Run Trivy
        uses: aquasecurity/trivy-action@master
        with:
          scan-type: 'config'
          scan-ref: 'terraform/'

  plan:
    name: Plan (${{ matrix.environment }})
    needs: lint
    runs-on: ubuntu-latest
    permissions:
      id-token: write
      contents: read
      pull-requests: write

    strategy:
      matrix:
        environment: [dev, staging, prod]

    steps:
      - uses: actions/checkout@v4

      - uses: google-github-actions/auth@v2
        with:
          workload_identity_provider: ${{ env.WORKLOAD_IDENTITY_PROVIDER }}
          service_account: ${{ env.SERVICE_ACCOUNT }}

      - uses: hashicorp/setup-terraform@v3
        with:
          terraform_version: ${{ env.TF_VERSION }}

      - name: Terraform Init
        working-directory: terraform/environments/${{ matrix.environment }}
        run: terraform init

      - name: Terraform Plan
        working-directory: terraform/environments/${{ matrix.environment }}
        run: terraform plan -no-color -out=tfplan 2>&1 | tee plan-output.txt

      - name: Post Plan to PR
        if: github.event_name == 'pull_request'
        uses: actions/github-script@v7
        with:
          script: |
            const fs = require('fs');
            const plan = fs.readFileSync(
              'terraform/environments/${{ matrix.environment }}/plan-output.txt', 'utf8'
            );
            const truncated = plan.length > 60000
              ? plan.substring(0, 60000) + '\n... (truncated)'
              : plan;
            github.rest.issues.createComment({
              issue_number: context.issue.number,
              owner: context.repo.owner,
              repo: context.repo.repo,
              body: `### Terraform Plan - ${{ matrix.environment }}\n\`\`\`\n${truncated}\n\`\`\``
            });

  apply:
    name: Apply (${{ matrix.environment }})
    needs: plan
    if: github.ref == 'refs/heads/main' && github.event_name == 'push'
    runs-on: ubuntu-latest
    permissions:
      id-token: write
      contents: read
    environment: ${{ matrix.environment }}

    strategy:
      matrix:
        environment: [dev, staging, prod]
      max-parallel: 1  # Deploy sequentially: dev -> staging -> prod

    steps:
      - uses: actions/checkout@v4

      - uses: google-github-actions/auth@v2
        with:
          workload_identity_provider: ${{ env.WORKLOAD_IDENTITY_PROVIDER }}
          service_account: ${{ env.SERVICE_ACCOUNT }}

      - uses: hashicorp/setup-terraform@v3
        with:
          terraform_version: ${{ env.TF_VERSION }}

      - name: Terraform Init
        working-directory: terraform/environments/${{ matrix.environment }}
        run: terraform init

      - name: Terraform Apply
        working-directory: terraform/environments/${{ matrix.environment }}
        run: terraform apply -auto-approve

  test:
    name: Integration Tests
    needs: apply
    runs-on: ubuntu-latest
    permissions:
      id-token: write
      contents: read

    steps:
      - uses: actions/checkout@v4

      - uses: google-github-actions/auth@v2
        with:
          workload_identity_provider: ${{ env.WORKLOAD_IDENTITY_PROVIDER }}
          service_account: ${{ env.SERVICE_ACCOUNT }}

      - uses: actions/setup-go@v5
        with:
          go-version: '1.21'

      - name: Run Terratest
        working-directory: test/
        run: go test -v -timeout 30m ./...
        env:
          GOOGLE_PROJECT: my-project
```

---

## CI/CD with Cloud Build

```yaml
# cloudbuild.yaml
steps:
  - id: 'terraform-init'
    name: 'hashicorp/terraform:1.7.0'
    entrypoint: 'sh'
    args:
      - '-c'
      - |
        cd terraform/environments/${_ENVIRONMENT}
        terraform init

  - id: 'terraform-plan'
    name: 'hashicorp/terraform:1.7.0'
    entrypoint: 'sh'
    args:
      - '-c'
      - |
        cd terraform/environments/${_ENVIRONMENT}
        terraform plan -out=tfplan

  - id: 'terraform-apply'
    name: 'hashicorp/terraform:1.7.0'
    entrypoint: 'sh'
    args:
      - '-c'
      - |
        cd terraform/environments/${_ENVIRONMENT}
        terraform apply tfplan

substitutions:
  _ENVIRONMENT: 'dev'

options:
  logging: CLOUD_LOGGING_ONLY
```

---

## Test Infrastructure Management

### Cleaning Up Test Resources

```bash
# Script to find and destroy orphaned test resources
#!/bin/bash
# scripts/cleanup-test-resources.sh

PROJECT_ID="my-project-test"
MAX_AGE_HOURS=4

# Find GKE clusters older than MAX_AGE_HOURS
gcloud container clusters list \
  --project="$PROJECT_ID" \
  --filter="name ~ ^test-" \
  --format="value(name,location,createTime)" | \
while read name location created; do
  age_hours=$(( ($(date +%s) - $(date -d "$created" +%s)) / 3600 ))
  if [ "$age_hours" -gt "$MAX_AGE_HOURS" ]; then
    echo "Deleting orphaned cluster: $name (age: ${age_hours}h)"
    gcloud container clusters delete "$name" \
      --location="$location" \
      --project="$PROJECT_ID" \
      --quiet
  fi
done
```

### Cost-Aware Testing

```go
// Use smaller, cheaper resources for tests
func getTestTerraformOptions(t *testing.T) *terraform.Options {
    return &terraform.Options{
        TerraformDir: "../terraform/environments/dev",
        Vars: map[string]interface{}{
            "machine_type":    "e2-small",     // Smallest usable
            "disk_size_gb":    30,              // Minimum
            "min_node_count":  1,               // Single node
            "max_node_count":  2,
            "spot":            true,            // Use Spot VMs
            "enable_addons":   false,           // Skip Helm charts
        },
    }
}
```

---

## Summary

| Test Type | Tool | When to Run | Duration |
|-----------|------|-------------|----------|
| Format | `terraform fmt` | Pre-commit | < 1s |
| Validate | `terraform validate` | Pre-commit | < 5s |
| Lint | tflint | Pre-commit, CI | < 10s |
| Security scan | Trivy/tfsec | CI | < 30s |
| Unit test | `terraform test` | CI | < 1m |
| Policy test | conftest/OPA | CI | < 1m |
| Integration | Terratest | CI (nightly) | 15-30m |
| E2E | Terratest | CI (weekly) | 30-60m |

Next: [08-debugging-war-stories.md](./08-debugging-war-stories.md) - Real GKE Production Failures.
