# Chapter 11: GKE Cluster Upgrades and Patch Management

## Table of Contents

1. [GKE Version Lifecycle and Release Channels](#gke-version-lifecycle-and-release-channels)
2. [Pre-Upgrade Checklist](#pre-upgrade-checklist)
3. [Control Plane Upgrade Process](#control-plane-upgrade-process)
4. [Node Pool Upgrade Strategies](#node-pool-upgrade-strategies)
5. [Patch Management](#patch-management)
6. [Post-Upgrade Validation](#post-upgrade-validation)
7. [Rollback Procedures](#rollback-procedures)
8. [Real-World Upgrade War Stories](#real-world-upgrade-war-stories)
9. [Organizational Patterns](#organizational-patterns)
10. [Terraform Patterns for Safe Upgrades](#terraform-patterns-for-safe-upgrades)

---

## GKE Version Lifecycle and Release Channels

### Understanding the Release Pipeline

GKE versions flow through three release channels before becoming generally available:

```
New K8s Release
      |
      v
  +--------+       +-----------+       +--------+
  | RAPID  | ----> | REGULAR   | ----> | STABLE |
  | (days) |       | (2-3 mo)  |       | (3-5 mo)|
  +--------+       +-----------+       +--------+
```

**RAPID Channel:**
- Receives new Kubernetes versions first (within days of GKE qualification)
- Best for: testing, early validation, development environments
- Risk: higher chance of bugs, shorter soak time
- Auto-upgrade: yes, within the RAPID release schedule
- Use case: "We want to catch compatibility issues before they hit staging"

**REGULAR Channel:**
- Receives versions 2-3 months after RAPID
- Best for: staging environments, non-critical production
- Risk: moderate; versions have been soaked in RAPID
- Auto-upgrade: yes, within the REGULAR release schedule
- Use case: "We want stability but also reasonably current versions"

**STABLE Channel:**
- Receives versions 3-5 months after RAPID
- Best for: production, regulated environments
- Risk: lowest; versions proven across RAPID and REGULAR
- Auto-upgrade: yes, within the STABLE release schedule
- Use case: "We prioritize stability and cannot tolerate surprises"

### Version Numbering

GKE versions follow the pattern: `<major>.<minor>.<patch>-gke.<gke-patch>`

Example: `1.29.1-gke.1589000`
- `1.29` = Kubernetes major.minor
- `1` = Kubernetes patch version
- `gke.1589000` = GKE-specific patch (security fixes, bug fixes)

### End-of-Life Schedule

Each Kubernetes minor version receives approximately 14 months of support in GKE:

| Event | Timeline |
|-------|----------|
| Version available in RAPID | Month 0 |
| Version available in REGULAR | Month 2-3 |
| Version available in STABLE | Month 3-5 |
| End of standard support | Month 14 |
| End of extended support (optional) | Month 24 |

After end-of-life, GKE auto-upgrades clusters to a supported version. Plan your upgrades proactively to avoid surprise forced upgrades.

### Checking Your Channel and Available Versions

```bash
# Check current cluster channel and version
gcloud container clusters describe CLUSTER_NAME \
  --region REGION \
  --format="table(name,currentMasterVersion,releaseChannel.channel)"

# List available versions per channel
gcloud container get-server-config \
  --region REGION \
  --flatten="channels" \
  --filter="channels.channel=STABLE" \
  --format="table(channels.channel,channels.defaultVersion,channels.validVersions)"

# Check version skew between master and nodes
gcloud container node-pools list \
  --cluster CLUSTER_NAME \
  --region REGION \
  --format="table(name,version)"
```

---

## Pre-Upgrade Checklist

Before any cluster upgrade, work through this checklist systematically. Skipping items has caused real outages.

### Infrastructure Checks

- [ ] **1. Current cluster health**: All nodes Ready, no pending pods, kube-system healthy
  ```bash
  kubectl get nodes
  kubectl get pods -n kube-system --field-selector=status.phase!=Running
  ```

- [ ] **2. Version compatibility**: Verify the target version is available in your release channel
  ```bash
  gcloud container get-server-config --region REGION
  ```

- [ ] **3. Version skew policy**: Kubernetes allows node versions to be up to 2 minor versions behind the control plane. Verify your current skew.
  ```bash
  gcloud container clusters describe CLUSTER --format="value(currentMasterVersion)"
  gcloud container node-pools list --cluster CLUSTER --format="table(name,version)"
  ```

- [ ] **4. Terraform state**: Ensure Terraform state is clean and no pending changes exist
  ```bash
  cd terraform/environments/<env>
  terraform plan -out=pre-upgrade.plan
  ```

- [ ] **5. Backup etcd / cluster state**: Export critical resource definitions
  ```bash
  kubectl get all --all-namespaces -o yaml > backup-all-resources.yaml
  ```

### Application Checks

- [ ] **6. PodDisruptionBudgets**: Ensure PDBs allow at least 1 disruption
  ```bash
  kubectl get pdb --all-namespaces -o custom-columns=\
  NAMESPACE:.metadata.namespace,NAME:.metadata.name,\
  MIN-AVAILABLE:.spec.minAvailable,MAX-UNAVAILABLE:.spec.maxUnavailable,\
  ALLOWED-DISRUPTIONS:.status.disruptionsAllowed
  ```

- [ ] **7. Pod anti-affinity**: Verify critical workloads have anti-affinity rules so replicas spread across nodes

- [ ] **8. Resource requests and limits**: Pods without requests may be evicted unpredictably during node drain

- [ ] **9. Graceful shutdown**: Applications handle SIGTERM properly and have appropriate `terminationGracePeriodSeconds`

- [ ] **10. Health probes**: Liveness and readiness probes are properly configured (not too aggressive)

### API and Compatibility Checks

- [ ] **11. Deprecated APIs**: Check for usage of APIs removed in the target version
  ```bash
  # Use kubectl to check for deprecated API usage
  kubectl get --raw /metrics | grep apiserver_requested_deprecated_apis

  # Or use pluto for static manifest scanning
  # https://github.com/FairwindsOps/pluto
  pluto detect-helm -o wide
  pluto detect-files -d manifests/
  ```

- [ ] **12. Admission webhooks**: Verify webhooks won't reject new-version resource formats
  ```bash
  kubectl get validatingwebhookconfigurations
  kubectl get mutatingwebhookconfigurations
  ```

- [ ] **13. Custom Resource Definitions**: CRDs using deprecated API versions must be updated
  ```bash
  kubectl get crd -o custom-columns=NAME:.metadata.name,VERSION:.spec.versions[*].name
  ```

- [ ] **14. Helm chart compatibility**: Verify all installed Helm charts support the target Kubernetes version
  ```bash
  helm list --all-namespaces
  ```

### Operational Checks

- [ ] **15. Maintenance window**: Schedule the upgrade within your maintenance window
  ```bash
  gcloud container clusters describe CLUSTER \
    --format="value(maintenancePolicy.window)"
  ```

- [ ] **16. Monitoring and alerting**: Ensure monitoring is active and on-call staff are aware

- [ ] **17. Rollback plan**: Document your rollback procedure before starting

- [ ] **18. Change ticket**: Create a change management ticket with approval

- [ ] **19. Communication**: Notify stakeholders of the upgrade window and expected impact

---

## Control Plane Upgrade Process

### How GKE Upgrades the Control Plane

When you upgrade a GKE control plane, the following happens behind the scenes:

1. GKE provisions new control plane VMs with the target version
2. The new control plane is configured with the same settings (RBAC, admission controllers, etc.)
3. The etcd data is migrated to the new control plane
4. Traffic is switched from old control plane to new control plane
5. Old control plane VMs are deleted

**During the upgrade:**
- The Kubernetes API server may be briefly unavailable (typically < 10 minutes for zonal, near-zero for regional)
- Existing workloads on nodes continue running
- `kubectl` commands may fail temporarily
- New deployments, scaling operations, and pod scheduling may be paused

### Regional vs. Zonal Control Plane Upgrades

**Zonal clusters:**
- Single control plane instance
- API server downtime during upgrade (5-30 minutes)
- Not recommended for production

**Regional clusters (recommended):**
- Three control plane replicas across zones
- Rolling upgrade: one replica upgraded at a time
- Near-zero API server downtime
- Slightly longer total upgrade time (15-45 minutes)

### Executing the Control Plane Upgrade

```bash
# Step 1: Verify target version
gcloud container get-server-config --region us-central1

# Step 2: Start the upgrade
gcloud container clusters upgrade CLUSTER_NAME \
  --region REGION \
  --master \
  --cluster-version=1.29.1-gke.1589000 \
  --quiet

# Step 3: Monitor progress
# Option A: Watch via gcloud
watch -n 30 "gcloud container operations list \
  --region REGION \
  --filter='operationType=UPGRADE_MASTER AND status!=DONE' \
  --format='table(name,operationType,status,startTime)'"

# Option B: Check in GCP Console
# https://console.cloud.google.com/kubernetes/clusters

# Step 4: Verify
gcloud container clusters describe CLUSTER_NAME \
  --region REGION \
  --format="value(currentMasterVersion)"
```

### Using the Upgrade Script

This project includes an automated upgrade script:

```bash
# Dry run first (always!)
./scripts/upgrade-cluster.sh staging 1.29.1-gke.1589000 --dry-run

# Execute the upgrade
./scripts/upgrade-cluster.sh staging 1.29.1-gke.1589000

# Auto-detect latest version for the channel
./scripts/upgrade-cluster.sh dev
```

---

## Node Pool Upgrade Strategies

### Strategy 1: In-Place Surge Upgrade (Default)

GKE's built-in surge upgrade is the standard approach. It creates new nodes before draining old ones.

```
Before:  [Node1-v1.28] [Node2-v1.28] [Node3-v1.28]
Step 1:  [Node1-v1.28] [Node2-v1.28] [Node3-v1.28] [Node4-v1.29]  <- surge node created
Step 2:  [Node1-v1.28] [Node2-v1.28] [             ] [Node4-v1.29]  <- Node3 drained & deleted
Step 3:  [Node1-v1.28] [Node2-v1.28] [Node5-v1.29]   [Node4-v1.29]  <- replacement created
...continues until all nodes upgraded
```

**Configuration:**
```hcl
# In Terraform - node pool upgrade settings
resource "google_container_node_pool" "pool" {
  upgrade_settings {
    max_surge       = 1    # Extra nodes created during upgrade
    max_unavailable = 0    # Nodes that can be unavailable (0 = safest)
    strategy        = "SURGE"
  }
}
```

| Setting | Conservative | Balanced | Aggressive |
|---------|-------------|----------|------------|
| max_surge | 1 | 3 | node_count |
| max_unavailable | 0 | 0 | 1 |
| Speed | Slow | Medium | Fast |
| Cost | +1 node | +3 nodes | +N nodes |
| Risk | Lowest | Low | Higher |

```bash
# Execute surge upgrade
gcloud container clusters upgrade CLUSTER_NAME \
  --region REGION \
  --node-pool=POOL_NAME \
  --quiet
```

### Strategy 2: Blue-Green Node Pool

Create an entirely new node pool at the target version, migrate workloads, then delete the old pool. This is the safest approach for critical production changes.

```
Phase 1: Create green pool
  Blue:  [Node1-v1.28] [Node2-v1.28] [Node3-v1.28]  <- running workloads
  Green: [Node4-v1.29] [Node5-v1.29] [Node6-v1.29]  <- empty

Phase 2: Cordon blue, workloads migrate to green
  Blue:  [Node1-v1.28*] [Node2-v1.28*] [Node3-v1.28*]  <- cordoned
  Green: [Node4-v1.29]  [Node5-v1.29]  [Node6-v1.29]   <- running workloads

Phase 3: Delete blue pool
  Green: [Node4-v1.29] [Node5-v1.29] [Node6-v1.29]  <- only pool
```

```bash
# Step 1: Create new node pool
gcloud container node-pools create worker-v129 \
  --cluster=CLUSTER_NAME \
  --region=REGION \
  --machine-type=e2-standard-4 \
  --num-nodes=3 \
  --node-version=1.29.1-gke.1589000

# Step 2: Cordon old nodes
for node in $(kubectl get nodes -l cloud.google.com/gke-nodepool=worker -o name); do
  kubectl cordon "$node"
done

# Step 3: Drain old nodes
for node in $(kubectl get nodes -l cloud.google.com/gke-nodepool=worker -o name); do
  kubectl drain "$node" --ignore-daemonsets --delete-emptydir-data --timeout=300s
done

# Step 4: Verify workloads on new pool
kubectl get pods --all-namespaces -o wide | grep worker-v129

# Step 5: Delete old pool (after validation)
gcloud container node-pools delete worker \
  --cluster=CLUSTER_NAME \
  --region=REGION \
  --quiet
```

### Strategy 3: Node Auto-Provisioning (NAP) During Upgrades

If you use NAP, GKE automatically provisions node pools based on pod requirements. During upgrades:

- NAP-created pools follow the same surge upgrade mechanism
- New NAP pools are created at the current master version
- Old NAP pools are upgraded or replaced automatically

```hcl
resource "google_container_cluster" "cluster" {
  cluster_autoscaling {
    enabled = true
    auto_provisioning_defaults {
      upgrade_settings {
        max_surge       = 1
        max_unavailable = 0
        strategy        = "SURGE"
      }
    }
  }
}
```

### Comparing Node Pool Upgrade Strategies

| Aspect | Surge Upgrade | Blue-Green | NAP |
|--------|--------------|------------|-----|
| Downtime risk | Low | Lowest | Low |
| Cost during upgrade | +surge nodes | +entire pool | Variable |
| Complexity | Low | Medium | Low |
| Rollback ease | Hard | Easy (keep old pool) | Medium |
| Terraform support | Native | Manual | Native |
| Best for | Standard upgrades | Major version jumps, critical prod | Auto-scaling workloads |

---

## Patch Management

### Node Image Upgrades vs. Kubernetes Version Upgrades

There are two types of "patching" in GKE:

**1. Kubernetes Version Upgrade:**
- Changes the kubelet and kube-proxy version on nodes
- Triggered by `gcloud container clusters upgrade --node-pool=POOL`
- Requires coordination with control plane version
- Follows version skew policy

**2. Node Image Upgrade:**
- Updates the OS image (Container-Optimized OS or Ubuntu)
- Includes kernel patches, security fixes, runtime updates
- Does NOT change the Kubernetes version
- Can be done independently of K8s upgrades
- Triggered by auto-upgrade or manual pool update

```bash
# Check current node image version
gcloud container node-pools describe POOL_NAME \
  --cluster CLUSTER \
  --region REGION \
  --format="value(version,config.imageType)"

# Force a node image upgrade
gcloud container clusters upgrade CLUSTER \
  --region REGION \
  --node-pool POOL_NAME \
  --quiet
```

### Release Channels and Auto-Upgrade

GKE clusters enrolled in a release channel receive automatic upgrades:

```bash
# Check auto-upgrade status
gcloud container node-pools describe POOL_NAME \
  --cluster CLUSTER \
  --region REGION \
  --format="value(management.autoUpgrade,management.autoRepair)"

# Disable auto-upgrade (not recommended for production)
gcloud container node-pools update POOL_NAME \
  --cluster CLUSTER \
  --region REGION \
  --no-enable-autoupgrade

# Enable auto-upgrade
gcloud container node-pools update POOL_NAME \
  --cluster CLUSTER \
  --region REGION \
  --enable-autoupgrade
```

**Best practice:** Keep auto-upgrade enabled but control timing with maintenance windows.

### Maintenance Windows and Exclusions

Control when GKE performs automatic upgrades:

```hcl
# In Terraform
resource "google_container_cluster" "cluster" {
  maintenance_policy {
    # Allow upgrades only Tuesday-Thursday, 2am-6am UTC
    recurring_window {
      start_time = "2024-01-01T02:00:00Z"
      end_time   = "2024-01-01T06:00:00Z"
      recurrence = "FREQ=WEEKLY;BYDAY=TU,WE,TH"
    }

    # Block upgrades during holiday season
    maintenance_exclusion {
      exclusion_name = "holiday-freeze"
      start_time     = "2024-12-15T00:00:00Z"
      end_time       = "2025-01-05T00:00:00Z"
      exclusion_options {
        scope = "NO_UPGRADES"
      }
    }

    # Block minor version upgrades during Q4
    maintenance_exclusion {
      exclusion_name = "q4-freeze"
      start_time     = "2024-10-01T00:00:00Z"
      end_time       = "2024-12-31T00:00:00Z"
      exclusion_options {
        scope = "NO_MINOR_UPGRADES"
      }
    }
  }
}
```

```bash
# Via gcloud
gcloud container clusters update CLUSTER \
  --region REGION \
  --maintenance-window-start "2024-01-01T02:00:00Z" \
  --maintenance-window-end "2024-01-01T06:00:00Z" \
  --maintenance-window-recurrence "FREQ=WEEKLY;BYDAY=TU,WE,TH"
```

### Security Bulletin Response

When Google publishes a security bulletin affecting GKE:

1. **Assess severity**: Check the bulletin at https://cloud.google.com/anthos/clusters/docs/security-bulletins
2. **Determine affected versions**: Match against your cluster versions
3. **Apply the fix**:
   - For node OS issues: node image upgrade (often available same day)
   - For Kubernetes issues: version upgrade (may need to wait for patched version)
   - For GKE-specific issues: usually automatic via release channel

```bash
# Check if your cluster is affected by a specific CVE
gcloud container clusters describe CLUSTER \
  --region REGION \
  --format="value(currentMasterVersion)"

# Rapid-response patching
./scripts/patch-nodes.sh prod --dry-run
./scripts/patch-nodes.sh prod
```

### Using the Patching Script

```bash
# Patch all node pools in an environment
./scripts/patch-nodes.sh dev

# Patch a specific node pool
./scripts/patch-nodes.sh staging system

# Dry run first
./scripts/patch-nodes.sh prod worker --dry-run

# Force rolling restart mode
PATCH_MODE=rolling ./scripts/patch-nodes.sh dev
```

---

## Post-Upgrade Validation

After every upgrade, systematically verify the cluster is healthy:

### Automated Validation Checklist

```bash
#!/bin/bash
# Post-upgrade validation steps

# 1. Verify versions
echo "=== Version Check ==="
gcloud container clusters describe CLUSTER --region REGION \
  --format="table(currentMasterVersion)"
gcloud container node-pools list --cluster CLUSTER --region REGION \
  --format="table(name,version,status)"

# 2. Node health
echo "=== Node Health ==="
kubectl get nodes -o wide
kubectl top nodes

# 3. System pods
echo "=== System Pods ==="
kubectl get pods -n kube-system --sort-by=.status.startTime
kubectl get pods -n kube-system --field-selector=status.phase!=Running,status.phase!=Succeeded

# 4. All namespace pod health
echo "=== Pod Health ==="
kubectl get pods --all-namespaces --field-selector=status.phase=Failed
kubectl get pods --all-namespaces | grep -E "CrashLoopBackOff|Error|ImagePullBackOff"

# 5. Service endpoints
echo "=== Service Endpoints ==="
kubectl get endpoints -A | awk '$2 == "<none>" {print "WARNING: no endpoints for " $1 "/" $0}'

# 6. Ingress health
echo "=== Ingress ==="
kubectl get ingress --all-namespaces
kubectl get svc -n ingress-nginx

# 7. DNS resolution
echo "=== DNS ==="
kubectl run dns-test --image=busybox:1.36 --rm -it --restart=Never -- \
  nslookup kubernetes.default.svc.cluster.local

# 8. Persistent volumes
echo "=== Storage ==="
kubectl get pv --sort-by=.status.phase
kubectl get pvc --all-namespaces --field-selector=status.phase!=Bound

# 9. Events (errors and warnings)
echo "=== Recent Events ==="
kubectl get events --all-namespaces --sort-by=.lastTimestamp \
  --field-selector=type!=Normal | tail -30

# 10. Custom health checks
echo "=== Application Health ==="
# Add your application-specific health check endpoints here
# curl -s http://my-app.example.com/healthz
```

### Monitoring Dashboard Checks

After upgrading, verify these in your monitoring system:

1. **API server latency**: Should return to pre-upgrade baseline within 15 minutes
2. **etcd latency**: Watch for increases above 100ms
3. **Node CPU/memory**: New nodes should stabilize within 10 minutes
4. **Pod restart count**: No unexpected restarts
5. **Error rate**: Application error rates should match pre-upgrade baseline
6. **DNS resolution time**: Should remain under 5ms
7. **Network policy enforcement**: Verify connectivity between allowed services

---

## Rollback Procedures

### Important: GKE Rollback Limitations

**Control plane rollback is NOT supported.** Once you upgrade the master, you cannot downgrade it. This is a fundamental constraint of Kubernetes and GKE.

**Node pool rollback IS supported** (within version skew limits). You can downgrade nodes to any version within the 2-minor-version skew policy.

### Node Pool Rollback

```bash
# Rollback node pool to previous version
gcloud container clusters upgrade CLUSTER_NAME \
  --region REGION \
  --node-pool POOL_NAME \
  --cluster-version PREVIOUS_VERSION

# Example: master is 1.29, roll nodes back to 1.28
gcloud container clusters upgrade my-cluster \
  --region us-central1 \
  --node-pool worker \
  --cluster-version 1.28.5-gke.1234567
```

### Blue-Green Rollback

If you used the blue-green strategy, rollback is straightforward:

```bash
# Step 1: Uncordon old (blue) nodes
for node in $(kubectl get nodes -l cloud.google.com/gke-nodepool=worker-old -o name); do
  kubectl uncordon "$node"
done

# Step 2: Cordon new (green) nodes
for node in $(kubectl get nodes -l cloud.google.com/gke-nodepool=worker-new -o name); do
  kubectl cordon "$node"
done

# Step 3: Drain new nodes
for node in $(kubectl get nodes -l cloud.google.com/gke-nodepool=worker-new -o name); do
  kubectl drain "$node" --ignore-daemonsets --delete-emptydir-data --timeout=300s
done

# Step 4: Delete new pool
gcloud container node-pools delete worker-new \
  --cluster CLUSTER_NAME \
  --region REGION --quiet
```

### Emergency Procedures

For severe issues after upgrade (total cluster failure):

1. **Create a new cluster** at the previous version using Terraform:
   ```bash
   cd terraform/environments/prod
   # Temporarily pin kubernetes_version to old version
   terraform apply -var="kubernetes_version=1.28.5-gke.1234567"
   ```

2. **Restore workloads** from the backup created pre-upgrade:
   ```bash
   kubectl apply -f /tmp/gke-upgrade-backup-*/deployments.yaml
   ```

3. **Redirect traffic** via DNS or load balancer changes

4. **Contact GCP support** for P1/P2 issues:
   - Premium support: https://cloud.google.com/support
   - Create a case with severity S1 for production-down scenarios

---

## Real-World Upgrade War Stories

### War Story 1: Deprecated API Versions

**Scenario:** Upgrading from 1.25 to 1.26 broke all Ingress resources.

**Root Cause:** The `networking.k8s.io/v1beta1` Ingress API was removed in 1.22 but many Helm charts still referenced it. A webhook was auto-converting, but the webhook itself was removed in 1.26.

**Symptoms:**
- `kubectl get ingress` returned empty
- All external traffic stopped routing
- Helm upgrades failed with API version errors

**Fix:**
```bash
# Scan for deprecated APIs before upgrade
pluto detect-helm -o wide
# Update all Helm charts to use networking.k8s.io/v1
helm upgrade ingress-nginx ingress-nginx/ingress-nginx --version 4.x
```

**Lesson:** Always run `pluto` or check deprecated API metrics before upgrading. Add this to your CI pipeline.

### War Story 2: PDB Blocking Drains

**Scenario:** Node pool upgrade hung for 6 hours during a staging upgrade.

**Root Cause:** A PodDisruptionBudget set `maxUnavailable: 0` on a single-replica deployment. The drain could never proceed because disrupting the only pod would violate the PDB.

**Symptoms:**
- Node pool status stuck at `UPGRADING`
- `kubectl get events` showed: `Cannot evict pod as it would violate the pod's disruption budget`
- Nodes stuck in `SchedulingDisabled` state

**Fix:**
```bash
# Identify the blocking PDB
kubectl get pdb --all-namespaces -o custom-columns=\
NS:.metadata.namespace,NAME:.metadata.name,ALLOWED:.status.disruptionsAllowed \
| grep " 0$"

# Temporarily relax the PDB
kubectl patch pdb my-pdb -n my-ns --type merge \
  -p '{"spec":{"maxUnavailable":1}}'

# Or scale up the deployment first so PDB allows disruption
kubectl scale deployment my-app -n my-ns --replicas=2
```

**Lesson:** Always audit PDBs before upgrades. Single-replica deployments with PDBs are a recipe for stuck upgrades. Enforce a minimum of 2 replicas for any workload with a PDB.

### War Story 3: Spot/Preemptible Node Eviction During Upgrades

**Scenario:** Production upgrade failed because spot nodes were preempted mid-upgrade.

**Root Cause:** During the surge upgrade, GKE was draining nodes. At the same time, GCP preempted a spot node that was running critical workloads. The surge node had not yet received the drained pods, causing a capacity gap.

**Symptoms:**
- Pods stuck in `Pending` for 10+ minutes
- Cluster autoscaler fighting with the upgrade process
- Some pods lost both replicas simultaneously

**Fix:**
```bash
# Use dedicated on-demand pools for critical workloads
# Apply node affinity to ensure critical pods avoid spot nodes
# Increase surge count during upgrades on mixed clusters
gcloud container node-pools update worker \
  --cluster CLUSTER --region REGION \
  --max-surge-upgrade=3 --max-unavailable-upgrade=0
```

**Lesson:** Never run critical production workloads on spot/preemptible nodes without on-demand fallback. During upgrades, temporarily increase surge count on mixed clusters.

### War Story 4: Dataplane V2 Migration Issues

**Scenario:** Enabling Dataplane V2 (Cilium-based) during a version upgrade caused network policy enforcement to break.

**Root Cause:** The migration from kube-proxy/Calico to Dataplane V2 (eBPF) changed how network policies were interpreted. Some policies that "worked" under Calico were technically invalid and silently failed under Cilium.

**Symptoms:**
- Inter-service communication broke for some services
- Network policies appeared applied but were not enforcing correctly
- DNS resolution intermittently failed

**Fix:**
```bash
# Validate network policies before migration
# Test with Cilium's policy validation tool
cilium policy validate -f network-policy.yaml

# Enable hubble to debug traffic flow
kubectl port-forward -n kube-system svc/hubble-relay 4245:80
hubble observe --namespace my-ns
```

**Lesson:** Dataplane V2 migration is effectively a network stack replacement. Test thoroughly in dev/staging. Do NOT combine it with a Kubernetes version upgrade -- do one at a time.

### War Story 5: Binary Authorization Blocking New Images

**Scenario:** After upgrading the control plane, new system pods failed to start because Binary Authorization rejected the new GKE system images.

**Root Cause:** Binary Authorization policy was configured to only allow images signed by a specific attestor. The new GKE version used updated system images that did not have the required attestation.

**Symptoms:**
- kube-system pods in `ImagePullBackOff`
- Binary Authorization audit logs showing `DENY` for GKE system images
- Cluster partially functional with old cached images

**Fix:**
```bash
# Exempt GKE system images from Binary Authorization
gcloud container binauthz policy update \
  --admission-whitelist-patterns="gcr.io/gke-release/*" \
  --admission-whitelist-patterns="gke.gcr.io/*"
```

**Lesson:** Always whitelist GKE system image registries in Binary Authorization policies. Test Binary Authorization policy changes in dev before applying to prod.

---

## Organizational Patterns

### Change Management Process

A mature GKE upgrade process follows this flow:

```
1. Version Assessment (Week -4)
   └── Review release notes
   └── Check deprecation warnings
   └── Identify breaking changes

2. Dev Upgrade (Week -3)
   └── Upgrade dev cluster
   └── Run automated tests
   └── Fix any compatibility issues

3. Staging Upgrade (Week -2)
   └── Upgrade staging cluster
   └── Run full integration tests
   └── Performance/load testing
   └── Soak for 1 week

4. Change Request (Week -1)
   └── Submit change ticket
   └── Get approval from SRE lead
   └── Notify stakeholders
   └── Schedule maintenance window

5. Production Upgrade (Week 0)
   └── Pre-upgrade checklist
   └── Backup current state
   └── Upgrade control plane
   └── Upgrade node pools (one at a time)
   └── Post-upgrade validation
   └── Monitor for 24-48 hours

6. Post-Mortem (Week +1)
   └── Document any issues
   └── Update runbooks
   └── Share learnings with team
```

### Upgrade Cadence

Recommended upgrade frequency by environment:

| Environment | Channel | Upgrade Frequency | Max Version Lag |
|-------------|---------|-------------------|-----------------|
| Dev | REGULAR | Every 2-4 weeks | 1 minor version ahead of prod |
| Staging | REGULAR | Every 4-6 weeks | Same or 1 minor ahead of prod |
| Prod | STABLE | Every 6-8 weeks | Within support window |

**Key rules:**
- Dev is always upgraded first
- Staging must be at the same or newer version as prod
- Prod is never upgraded without staging validation
- Maximum 2 minor versions between any environment
- Never skip a minor version (1.27 -> 1.29 is not allowed; go 1.27 -> 1.28 -> 1.29)

### Using Staging as a Canary for Prod Upgrades

The staging environment serves as a canary for production:

```
Day 1:  Upgrade staging
Day 2:  Run smoke tests
Day 3:  Run load tests
Day 4:  Monitor metrics (error rate, latency, resource usage)
Day 5:  Review findings with SRE team
Day 6:  Go/No-Go decision for prod
Day 7:  Upgrade prod (if Go)
Day 14: Close change ticket
```

**What to watch for during staging soak:**
- Error rate changes (even small increases)
- Memory usage patterns (leaks may take days to appear)
- API latency percentiles (p50, p95, p99)
- Pod restart frequency
- Cluster autoscaler behavior
- Network policy enforcement
- Storage performance

### Runbook Template

Use this template for each upgrade:

```markdown
## Upgrade Runbook: [env] to [version]

### Metadata
- Date: YYYY-MM-DD
- Operator: [name]
- Change Ticket: [link]
- Approval: [approver name]

### Pre-Flight
- [ ] Pre-upgrade checklist completed
- [ ] Backup saved to: [path]
- [ ] Team notified in #infrastructure channel
- [ ] On-call SRE aware: [name]

### Execution
- [ ] Control plane upgrade started at: HH:MM
- [ ] Control plane upgrade completed at: HH:MM
- [ ] Node pool [name] upgrade started at: HH:MM
- [ ] Node pool [name] upgrade completed at: HH:MM

### Validation
- [ ] All nodes Ready
- [ ] All system pods Running
- [ ] No CrashLoopBackOff pods
- [ ] Service endpoints healthy
- [ ] Application health checks passing
- [ ] Monitoring dashboard green

### Issues Encountered
- [description of any issues and resolution]

### Post-Upgrade
- [ ] Monitoring stable for 2 hours
- [ ] Change ticket updated
- [ ] Runbook archived
```

---

## Terraform Patterns for Safe Upgrades

### Release Channel Configuration

Configure your clusters to use release channels in Terraform:

```hcl
# terraform/environments/dev/main.tf
module "gke" {
  source          = "../../modules/gke"
  release_channel = "REGULAR"
  # kubernetes_version is optional when using release channels
  # GKE will auto-select the default version for the channel
}

# terraform/environments/staging/main.tf
module "gke" {
  source          = "../../modules/gke"
  release_channel = "REGULAR"
}

# terraform/environments/prod/main.tf
module "gke" {
  source          = "../../modules/gke"
  release_channel = "STABLE"
}
```

### Lifecycle ignore_changes During Upgrades

When performing manual upgrades via `gcloud`, you must prevent Terraform from reverting the version:

```hcl
resource "google_container_cluster" "primary" {
  name     = var.cluster_name
  location = var.region

  min_master_version = var.kubernetes_version
  release_channel {
    channel = var.release_channel
  }

  # CRITICAL: Ignore version changes made outside Terraform
  # This prevents Terraform from downgrading after a manual upgrade
  lifecycle {
    ignore_changes = [
      min_master_version,
      node_version,
    ]
  }
}

resource "google_container_node_pool" "pools" {
  for_each = var.node_pools

  name       = each.key
  cluster    = google_container_cluster.primary.id
  node_count = each.value.node_count

  version = each.value.version

  # Ignore version changes from manual upgrades
  lifecycle {
    ignore_changes = [
      version,
      node_count,  # Also ignore if autoscaler changed count
    ]
  }

  upgrade_settings {
    max_surge       = each.value.max_surge
    max_unavailable = each.value.max_unavailable
    strategy        = "SURGE"
  }
}
```

**When to use `ignore_changes`:**
- During the upgrade window (manual `gcloud` upgrades)
- When release channel auto-upgrade is active
- When cluster autoscaler manages node counts

**When NOT to use `ignore_changes`:**
- During initial cluster provisioning
- When you want Terraform to be the sole version authority
- When testing version pinning

### Blue-Green Node Pools in Terraform

Implement blue-green node pools using Terraform:

```hcl
variable "active_pool_color" {
  description = "Which pool color is active: blue or green"
  type        = string
  default     = "blue"
}

variable "pool_versions" {
  type = map(string)
  default = {
    blue  = "1.28.5-gke.1234567"
    green = "1.29.1-gke.1589000"
  }
}

# Blue pool
resource "google_container_node_pool" "blue" {
  name     = "worker-blue"
  cluster  = google_container_cluster.primary.id
  location = var.region

  node_count = var.active_pool_color == "blue" ? var.desired_node_count : 0

  version = var.pool_versions["blue"]

  node_config {
    machine_type = "e2-standard-4"
    labels = {
      pool-color = "blue"
    }
    taint {
      key    = "pool-color"
      value  = "blue"
      effect = var.active_pool_color == "blue" ? "NO_EFFECT" : "NO_SCHEDULE"
    }
  }
}

# Green pool
resource "google_container_node_pool" "green" {
  name     = "worker-green"
  cluster  = google_container_cluster.primary.id
  location = var.region

  node_count = var.active_pool_color == "green" ? var.desired_node_count : 0

  version = var.pool_versions["green"]

  node_config {
    machine_type = "e2-standard-4"
    labels = {
      pool-color = "green"
    }
    taint {
      key    = "pool-color"
      value  = "green"
      effect = var.active_pool_color == "green" ? "NO_EFFECT" : "NO_SCHEDULE"
    }
  }
}
```

**Blue-green upgrade workflow:**

```bash
# Step 1: Update pool_versions.green to target version
# Step 2: Scale up green pool
terraform apply -var="active_pool_color=green"

# Step 3: Verify workloads migrated
kubectl get pods -o wide | grep worker-green

# Step 4: Scale down blue pool (next Terraform apply)
# Step 5: Update pool_versions.blue for next cycle
```

### Safe Terraform Upgrade Workflow

```bash
# 1. Plan first (always)
cd terraform/environments/staging
terraform plan -var="kubernetes_version=1.29.1-gke.1589000" -out=upgrade.plan

# 2. Review the plan carefully
# Look for: destroy/recreate of node pools (should be update-in-place)
# Look for: unexpected resource changes

# 3. Apply with the saved plan
terraform apply upgrade.plan

# 4. Alternatively, use targeted applies for safety
# Upgrade control plane only
terraform apply -target=module.gke.google_container_cluster.primary

# Then upgrade node pools one at a time
terraform apply -target=module.gke.google_container_node_pool.pools["system"]
terraform apply -target=module.gke.google_container_node_pool.pools["worker"]
```

### Version Pinning Strategy

```hcl
# terraform/environments/prod/terraform.tfvars
kubernetes_version = "1.28.5-gke.1234567"

# After successful staging upgrade, update prod:
# kubernetes_version = "1.29.1-gke.1589000"
```

**Version pinning rules:**
- Always pin exact versions in prod (including GKE patch)
- Staging can use minor version pins (`1.29`)
- Dev can use channel defaults (no pin)
- Update pins in version control with the change ticket reference

---

## Quick Reference

### Essential Commands

```bash
# Check cluster version
gcloud container clusters describe CLUSTER --region REGION \
  --format="value(currentMasterVersion)"

# List available versions
gcloud container get-server-config --region REGION

# Upgrade control plane
gcloud container clusters upgrade CLUSTER --region REGION \
  --master --cluster-version=VERSION --quiet

# Upgrade node pool
gcloud container clusters upgrade CLUSTER --region REGION \
  --node-pool=POOL --quiet

# Check upgrade operations
gcloud container operations list --region REGION \
  --filter="operationType:UPGRADE"

# Use the project scripts
./scripts/upgrade-cluster.sh <env> [version] [--dry-run]
./scripts/patch-nodes.sh <env> [pool] [--dry-run]
```

### Emergency Contacts

- **GCP Support**: https://cloud.google.com/support
- **GKE Release Notes**: https://cloud.google.com/kubernetes-engine/docs/release-notes
- **Security Bulletins**: https://cloud.google.com/anthos/clusters/docs/security-bulletins
- **Version Support Policy**: https://cloud.google.com/kubernetes-engine/versioning
