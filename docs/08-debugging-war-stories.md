# Real GKE Production Failures and War Stories

## Table of Contents
1. [IP Exhaustion in Secondary Ranges](#ip-exhaustion-in-secondary-ranges)
2. [Private Cluster Master Unreachable](#private-cluster-master-unreachable)
3. [Workload Identity Permission Errors](#workload-identity-permission-errors)
4. [Node Pool Upgrade Failures](#node-pool-upgrade-failures)
5. [Cloud NAT Port Exhaustion](#cloud-nat-port-exhaustion)
6. [Dataplane V2 Network Policy Issues](#dataplane-v2-network-policy-issues)
7. [Terraform State Lock Stuck](#terraform-state-lock-stuck)
8. [GKE API Quota Exceeded](#gke-api-quota-exceeded)
9. [Persistent Volume Mount Failures](#persistent-volume-mount-failures)
10. [DNS Resolution Failures in Private Clusters](#dns-resolution-failures-in-private-clusters)
11. [Debugging Methodology](#debugging-methodology)

---

## IP Exhaustion in Secondary Ranges

### The Scenario

A production cluster starts showing pod scheduling failures. New pods remain in `Pending`
state with the event: `"FailedScheduling: insufficient pod IPs"`.

### Root Cause

The secondary IP range for pods was sized too small. Each node reserves a /24 block
(256 IPs) by default, regardless of how many pods actually run on the node.

```
Original configuration:
  Pod CIDR: 10.4.0.0/17        = 32,768 IPs
  Per node allocation: /24      = 256 IPs per node
  Maximum nodes: 32,768 / 256   = 128 nodes

After scaling to 150 nodes:
  128 nodes consumed all pod IPs
  Remaining 22 nodes cannot get a pod CIDR allocation
  New pods on these nodes fail to schedule
```

### Symptoms

```bash
# Pods stuck in Pending
kubectl get pods -A | grep Pending

# Events show the issue
kubectl describe pod stuck-pod
# Events:
#   Warning  FailedScheduling  default-scheduler
#   0/150 nodes are available: 22 nodes had untolerated taint
#   {node.kubernetes.io/network-unavailable}

# Node events
kubectl describe node affected-node
# Events:
#   Warning  InsufficientFreePodIPs  ...
```

### The Fix

You cannot change the secondary IP range of an existing subnet without recreating it
and the cluster. The solution:

```hcl
# Option 1: Use a larger pod CIDR from the start
resource "google_compute_subnetwork" "gke" {
  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = "10.4.0.0/14"   # /14 = 262,144 IPs = 1,024 nodes
  }
}

# Option 2: Reduce per-node pod allocation
resource "google_container_node_pool" "general" {
  max_pods_per_node = 32  # Uses /26 (64 IPs) instead of /24 (256 IPs)
  # This allows 4x more nodes for the same pod CIDR
}

# Option 3: Add a secondary range and create a new node pool
# (requires careful migration)
```

### Prevention

```
Rule of thumb for pod CIDR sizing:
  - /14 (262,144 IPs): Up to 1,024 nodes with default /24 per node
  - /17 (32,768 IPs): Up to 128 nodes -- too small for most production clusters
  - /20 (4,096 IPs): Up to 16 nodes -- only for small dev clusters

Always use at least /14 for production clusters.
```

---

## Private Cluster Master Unreachable

### The Scenario

After deploying a private GKE cluster, `kubectl` commands fail with:

```
Unable to connect to the server: dial tcp 172.16.0.2:443: i/o timeout
```

Terraform also fails when trying to deploy Helm charts or Kubernetes resources.

### Root Cause Analysis

```
Cause 1: Master authorized networks not configured
  - The client IP is not in the allowed CIDR list
  - Cloud Shell / Cloud Build IPs change frequently

Cause 2: Private endpoint enabled, client is outside VPC
  - With enable_private_endpoint = true, the master has NO public IP
  - kubectl only works from within the VPC or via VPN/IAP tunnel

Cause 3: VPC peering route not propagated
  - The master lives in a Google-managed VPC peered with your VPC
  - The peering route for 172.16.0.0/28 may not be visible
```

### Debugging Steps

```bash
# Step 1: Check if you can reach the master
gcloud container clusters describe my-cluster \
  --region=us-central1 \
  --format='value(endpoint, privateClusterConfig)'

# Step 2: Check master authorized networks
gcloud container clusters describe my-cluster \
  --region=us-central1 \
  --format='yaml(masterAuthorizedNetworksConfig)'

# Step 3: Check your current IP
curl -s https://ifconfig.me

# Step 4: If private endpoint, check VPC peering
gcloud compute networks peerings list --network=my-vpc

# Step 5: Check peering routes
gcloud compute routes list --filter="network=my-vpc"
```

### The Fix

```hcl
# Fix 1: Add your CIDR to master authorized networks
master_authorized_networks_config {
  cidr_blocks {
    cidr_block   = "0.0.0.0/0"  # Allow all (dev only!)
    display_name = "All (temporary)"
  }

  # For CI/CD, enable GCP public CIDRs
  gcp_public_cidrs_access_enabled = true
}

# Fix 2: Use private endpoint with IAP tunnel
# (In CI/CD, run from within the VPC using Cloud Build private pool)

# Fix 3: Use a connect gateway (GKE Enterprise)
# gcloud container fleet memberships generate-gateway-rbac ...
```

### Terraform Workaround for Private Clusters

```hcl
# When Terraform runs outside the VPC, the Helm/Kubernetes providers
# cannot reach the private master. Use a bastion host or Cloud Build.

# Option: Use connect gateway
provider "kubernetes" {
  host  = "https://connectgateway.googleapis.com/v1/projects/${var.project_number}/locations/${var.region}/gkeMemberships/${var.cluster_name}"
  token = data.google_client_config.default.access_token
}
```

---

## Workload Identity Permission Errors

### The Scenario

An application pod logs: `"Error: googleapi: Error 403: Caller does not have permission"`.
The pod is supposed to use Workload Identity but is falling back to the node service account
or getting no credentials at all.

### Root Cause Analysis

```
Cause 1: Missing workloadIdentityUser binding
  - The K8s ServiceAccount is not bound to the GCP SA
  - The binding has a typo in the namespace/name

Cause 2: Pod not using the correct K8s ServiceAccount
  - Deployment spec does not set serviceAccountName
  - Using "default" ServiceAccount which has no WI binding

Cause 3: Node metadata server not configured
  - Node pool missing workload_metadata_config { mode = "GKE_METADATA" }
  - Pod is hitting the Compute Engine metadata server instead

Cause 4: Annotation missing on K8s ServiceAccount
  - iam.gke.io/gcp-service-account annotation is missing or wrong
```

### Debugging Steps

```bash
# Step 1: Check if the pod is using the right ServiceAccount
kubectl get pod my-pod -o jsonpath='{.spec.serviceAccountName}'

# Step 2: Check if the K8s SA has the annotation
kubectl get sa my-sa -n my-namespace -o yaml
# Look for: iam.gke.io/gcp-service-account: my-sa@project.iam.gserviceaccount.com

# Step 3: Check the IAM binding
gcloud iam service-accounts get-iam-policy my-sa@project.iam.gserviceaccount.com
# Look for:
# - members:
#   - serviceAccount:project.svc.id.goog[namespace/sa-name]
#   role: roles/iam.workloadIdentityUser

# Step 4: Test from inside the pod
kubectl exec -it my-pod -- curl -s \
  -H "Metadata-Flavor: Google" \
  http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/email

# Expected: my-sa@project.iam.gserviceaccount.com
# If you see: compute@developer.gserviceaccount.com -> WI is NOT working

# Step 5: Check node pool configuration
gcloud container node-pools describe my-pool \
  --cluster=my-cluster \
  --region=us-central1 \
  --format='value(config.workloadMetadataConfig.mode)'
# Expected: GKE_METADATA
```

### The Fix (Complete Terraform)

```hcl
# 1. Cluster-level Workload Identity
resource "google_container_cluster" "primary" {
  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }
}

# 2. Node pool metadata mode
resource "google_container_node_pool" "general" {
  node_config {
    workload_metadata_config {
      mode = "GKE_METADATA"  # MUST be set
    }
  }
}

# 3. GCP Service Account
resource "google_service_account" "app" {
  account_id = "my-app-sa"
}

# 4. Permissions for the GCP SA
resource "google_project_iam_member" "app_permissions" {
  project = var.project_id
  role    = "roles/storage.objectViewer"
  member  = "serviceAccount:${google_service_account.app.email}"
}

# 5. Workload Identity binding -- THE CRITICAL STEP
resource "google_service_account_iam_member" "wi_binding" {
  service_account_id = google_service_account.app.name
  role               = "roles/iam.workloadIdentityUser"
  # FORMAT: serviceAccount:PROJECT.svc.id.goog[NAMESPACE/K8S_SA_NAME]
  member = "serviceAccount:${var.project_id}.svc.id.goog[${var.namespace}/${var.k8s_sa_name}]"
}

# 6. K8s ServiceAccount with annotation
resource "kubernetes_service_account" "app" {
  metadata {
    name      = var.k8s_sa_name
    namespace = var.namespace
    annotations = {
      "iam.gke.io/gcp-service-account" = google_service_account.app.email
    }
  }
}

# 7. Deployment using the ServiceAccount
resource "kubernetes_deployment" "app" {
  metadata {
    name      = "my-app"
    namespace = var.namespace
  }
  spec {
    template {
      spec {
        service_account_name = kubernetes_service_account.app.metadata[0].name
        # ...
      }
    }
  }
}
```

---

## Node Pool Upgrade Failures

### The Scenario

A GKE node pool upgrade stalls. Nodes are being drained but pods are not evicting,
causing the upgrade to hang for hours.

### Root Cause Analysis

```
Cause 1: PodDisruptionBudget (PDB) too restrictive
  - PDB allows zero disruptions: minAvailable equals current replicas
  - The drain operation cannot evict any pods
  - Upgrade hangs indefinitely

Cause 2: Stuck finalizers
  - Pods have finalizers that never complete
  - Kubelet waits for finalizer removal before terminating

Cause 3: Node affinity prevents rescheduling
  - Pod has nodeSelector for the specific node being drained
  - No other node matches, so pod stays Pending

Cause 4: Local storage prevents eviction
  - Pod uses emptyDir and does not tolerate eviction
  - Drain command respects this unless --delete-emptydir-data is set
```

### Debugging Steps

```bash
# Check upgrade status
gcloud container operations list \
  --filter="operationType=UPGRADE_NODES AND status=RUNNING" \
  --region=us-central1

# Check which nodes are being drained
kubectl get nodes -o custom-columns=\
  'NAME:.metadata.name,STATUS:.status.conditions[?(@.type=="Ready")].status,SCHEDULABLE:.spec.unschedulable'

# Check PDBs
kubectl get pdb -A
# Look for PDBs where ALLOWED DISRUPTIONS = 0

# Check pods on the draining node
kubectl get pods --all-namespaces --field-selector spec.nodeName=<draining-node>

# Check for stuck finalizers
kubectl get pods -A -o json | jq '.items[] | select(.metadata.finalizers != null) | {name: .metadata.name, namespace: .metadata.namespace, finalizers: .metadata.finalizers}'
```

### The Fix

```hcl
# Configure upgrade settings to handle these cases
resource "google_container_node_pool" "general" {
  management {
    auto_repair  = true
    auto_upgrade = true
  }

  upgrade_settings {
    # Surge upgrade: create new nodes before draining old ones
    strategy        = "SURGE"
    max_surge       = 1     # Create 1 extra node during upgrade
    max_unavailable = 0     # Never have fewer nodes than desired

    # Blue-green upgrade: create an entire new node pool
    # strategy = "BLUE_GREEN"
    # blue_green_settings {
    #   node_pool_soak_duration = "3600s"
    #   standard_rollout_policy {
    #     batch_percentage    = 0.5
    #     batch_soak_duration = "300s"
    #   }
    # }
  }
}
```

```yaml
# Fix PDB: Allow at least 1 disruption
apiVersion: policy/v1
kind: PodDisruptionBudget
metadata:
  name: app-pdb
spec:
  maxUnavailable: 1      # Allow 1 pod to be disrupted
  # NOT: minAvailable: 3  (if you have exactly 3 replicas, this allows 0 disruptions)
  selector:
    matchLabels:
      app: my-app
```

---

## Cloud NAT Port Exhaustion

### The Scenario

Applications start seeing intermittent connection timeouts to external APIs.
Cloud Logging shows NAT port exhaustion warnings.

### Root Cause

Each Cloud NAT IP address provides 64,512 ports. With the default `ENDPOINT_INDEPENDENT_MAPPING`,
each VM gets a fixed allocation. When nodes have many pods making outbound connections,
the port allocation runs out.

```
Default configuration:
  NAT IPs: 1 (auto-allocated)
  Ports per VM: 64 (minimum)
  Max concurrent connections per VM: 64
  Pods per node: up to 110
  If each pod makes 2 connections: 220 > 64 ports -> EXHAUSTION
```

### Symptoms

```bash
# Check Cloud NAT logs
gcloud logging read \
  'resource.type="nat_gateway" AND jsonPayload.allocation_status="DROPPED"' \
  --project=my-project \
  --limit=10

# Check NAT status
gcloud compute routers nats describe my-nat \
  --router=my-router \
  --region=us-central1 \
  --format=yaml
```

### The Fix

```hcl
resource "google_compute_router_nat" "nat" {
  name   = "gke-nat"
  router = google_compute_router.router.name
  region = var.region

  # Option 1: Use manual IP allocation with more IPs
  nat_ip_allocate_option = "MANUAL_ONLY"
  nat_ips                = google_compute_address.nat_ips[*].self_link

  # Option 2: Increase minimum ports per VM
  min_ports_per_vm = 4096  # Up from default 64

  # Option 3: Enable Dynamic Port Allocation
  enable_dynamic_port_allocation = true
  min_ports_per_vm               = 256
  max_ports_per_vm               = 32768

  # Option 4: Use endpoint-independent mapping (better port reuse)
  enable_endpoint_independent_mapping = false

  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# Allocate multiple NAT IPs
resource "google_compute_address" "nat_ips" {
  count  = 4  # Each IP provides 64,512 ports
  name   = "nat-ip-${count.index}"
  region = var.region
}
```

---

## Dataplane V2 Network Policy Issues

### The Scenario

After enabling Dataplane V2, inter-service communication breaks. Services that
previously communicated freely are now blocked.

### Root Cause

Dataplane V2 uses Cilium for network policy enforcement. Unlike the legacy kube-proxy
approach, Cilium enforces network policies by default, including some implicit behaviors:

```
Common issues:
1. NetworkPolicy that selects pods in namespace A blocks traffic from namespace B
   (expected behavior, but new with Dataplane V2 if policies were not enforced before)

2. Health check traffic from Google Load Balancers is blocked
   (need to allow source ranges: 35.191.0.0/16, 130.211.0.0/22)

3. NodeLocal DNSCache traffic is blocked
   (need to allow UDP/TCP 53 to kube-system)
```

### Debugging

```bash
# Check Cilium status (Dataplane V2 uses Cilium)
kubectl -n kube-system get pods -l k8s-app=cilium

# Check Cilium policy enforcement
kubectl -n kube-system exec cilium-xxxxx -- cilium endpoint list

# Check network policy logs (Dataplane V2 feature)
kubectl -n kube-system logs -l k8s-app=cilium | grep -i policy

# Check all network policies
kubectl get networkpolicy -A

# Test connectivity between pods
kubectl exec -it frontend-pod -- wget -qO- http://backend-svc.backend-ns:8080/health
```

### The Fix

```yaml
# Allow health checks from Google Load Balancers
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-google-health-checks
  namespace: production
spec:
  podSelector: {}
  policyTypes:
    - Ingress
  ingress:
    - from:
        - ipBlock:
            cidr: 35.191.0.0/16
        - ipBlock:
            cidr: 130.211.0.0/22
        - ipBlock:
            cidr: 209.85.152.0/22
        - ipBlock:
            cidr: 209.85.204.0/22

---
# Allow DNS resolution
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-dns
  namespace: production
spec:
  podSelector: {}
  policyTypes:
    - Egress
  egress:
    - to:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: kube-system
      ports:
        - protocol: UDP
          port: 53
        - protocol: TCP
          port: 53

---
# Allow traffic between frontend and backend
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-frontend-to-backend
  namespace: production
spec:
  podSelector:
    matchLabels:
      app: backend
  policyTypes:
    - Ingress
  ingress:
    - from:
        - podSelector:
            matchLabels:
              app: frontend
      ports:
        - protocol: TCP
          port: 8080
```

---

## Terraform State Lock Stuck

### The Scenario

```
Error: Error acquiring the state lock
Lock Info:
  ID:        abc123
  Path:      gs://my-state-bucket/gke/prod/default.tflock
  Operation: OperationTypeApply
  Who:       ci-runner@build-12345
  Created:   2024-01-15 10:30:00 UTC
```

### Root Cause

A previous Terraform process (CI/CD pipeline, developer laptop) crashed or was killed
without releasing the lock.

### The Fix

```bash
# Step 1: Verify no other process is running
# Check CI/CD pipelines, ask teammates

# Step 2: Force unlock
terraform force-unlock abc123

# Step 3: If force-unlock fails, manually delete the lock file
gsutil rm gs://my-state-bucket/gke/prod/default.tflock

# Step 4: Verify state is not corrupted
terraform state pull | jq '.serial'
terraform plan  # Should work now
```

---

## GKE API Quota Exceeded

### The Scenario

Terraform apply fails with: `"googleapi: Error 429: Quota exceeded for quota group"`.

### The Fix

```bash
# Check current quotas
gcloud compute regions describe us-central1 \
  --format='yaml(quotas)'

# Request quota increase
gcloud compute regions describe us-central1 \
  --format='table(quotas.metric,quotas.limit,quotas.usage)'

# In Terraform, reduce parallelism
terraform apply -parallelism=2
```

---

## Persistent Volume Mount Failures

### The Scenario

Pods using PersistentVolumeClaims are stuck in `ContainerCreating` with the error:
`"FailedMount: MountVolume.MountDevice failed for volume..."`.

### Common Causes and Fixes

```bash
# Check PVC status
kubectl get pvc -n my-namespace

# Check events
kubectl describe pod stuck-pod -n my-namespace

# Cause 1: PD is in a different zone than the node
# Fix: Use regional PDs or topology-aware provisioning
```

```hcl
# Use the GKE PD CSI driver with topology
resource "kubernetes_storage_class" "regional_ssd" {
  metadata {
    name = "regional-ssd"
  }
  storage_provisioner = "pd.csi.storage.gke.io"
  reclaim_policy      = "Retain"
  volume_binding_mode = "WaitForFirstConsumer"  # KEY: Schedule-aware binding
  parameters = {
    type             = "pd-ssd"
    replication-type = "regional-pd"
  }
}
```

---

## DNS Resolution Failures in Private Clusters

### The Scenario

Pods in a private cluster cannot resolve external DNS names. Internal service discovery
works, but `google.com`, `api.github.com`, etc., fail to resolve.

### Root Cause

Private clusters need Cloud DNS or a custom DNS forwarder for external resolution.
The default kube-dns forwards to Google Public DNS (8.8.8.8), but private nodes
cannot reach 8.8.8.8 directly without Cloud NAT.

### The Fix

```hcl
# Option 1: Use Cloud DNS (recommended)
resource "google_container_cluster" "primary" {
  dns_config {
    cluster_dns        = "CLOUD_DNS"
    cluster_dns_scope  = "CLUSTER_SCOPE"
    cluster_dns_domain = "cluster.local"
  }
}

# Option 2: Ensure Cloud NAT covers DNS traffic
resource "google_compute_router_nat" "nat" {
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
  # This includes pod IPs, so kube-dns pods can reach 8.8.8.8
}
```

---

## Debugging Methodology

### The GKE Debugging Ladder

```
Level 1: kubectl
  kubectl get events -A --sort-by='.lastTimestamp'
  kubectl describe pod/node/service <name>
  kubectl logs <pod> --previous

Level 2: GCP Console / gcloud
  gcloud container clusters describe <cluster>
  gcloud container operations list
  gcloud logging read <filter>

Level 3: GKE Cluster Logs (Cloud Logging)
  resource.type="k8s_cluster"
  resource.type="k8s_node"
  resource.type="k8s_pod"

Level 4: Network Debugging
  gcloud compute firewall-rules list
  gcloud compute routes list
  gcloud compute networks subnets describe <subnet>

Level 5: Terraform State
  terraform state list
  terraform state show <resource>
  terraform plan (to detect drift)
```

### Essential kubectl Commands for Debugging

```bash
# All events in the last hour, sorted
kubectl get events -A --sort-by='.lastTimestamp' | tail -50

# Pods not in Running state
kubectl get pods -A --field-selector='status.phase!=Running'

# Node resource utilization
kubectl top nodes
kubectl top pods -A --sort-by=memory

# Check node conditions
kubectl get nodes -o custom-columns=\
'NAME:.metadata.name,READY:.status.conditions[?(@.type=="Ready")].status,DISK_PRESSURE:.status.conditions[?(@.type=="DiskPressure")].status,MEM_PRESSURE:.status.conditions[?(@.type=="MemoryPressure")].status'

# Network policy test
kubectl run nettest --rm -it --image=nicolaka/netshoot -- bash
# Inside: curl -v http://service.namespace:port
```

---

## Summary

| Failure | Root Cause | Prevention |
|---------|------------|------------|
| IP exhaustion | Pod CIDR too small | Use /14 for production |
| Master unreachable | Missing authorized networks | Configure authorized CIDRs in Terraform |
| WI permission errors | Missing IAM binding | Automate all 6 WI steps in Terraform |
| Upgrade stalls | Restrictive PDB | Use maxUnavailable instead of minAvailable |
| NAT port exhaustion | Default 64 ports/VM | Enable dynamic port allocation |
| Network policy blocks | Dataplane V2 enforcement | Add health check and DNS allow rules |
| State lock stuck | Crashed process | Use `force-unlock` after verification |
| Quota exceeded | Too many parallel operations | Reduce parallelism, request quota increase |

Next: [09-visual-explanations.md](./09-visual-explanations.md) - ASCII Diagrams.
