# Interview Preparation: GKE, Terraform, and GCP

## Table of Contents
1. [Junior Level (0-2 years)](#junior-level-0-2-years)
2. [Mid Level (2-5 years)](#mid-level-2-5-years)
3. [Senior Level (5-8 years)](#senior-level-5-8-years)
4. [Staff Level (8+ years)](#staff-level-8-years)
5. [GKE-Specific Architecture Questions](#gke-specific-architecture-questions)
6. [GCP Networking Questions](#gcp-networking-questions)
7. [GCP Security Questions](#gcp-security-questions)
8. [Terraform Deep Dive Questions](#terraform-deep-dive-questions)
9. [Scenario-Based Questions](#scenario-based-questions)
10. [System Design Questions](#system-design-questions)

---

## Junior Level (0-2 years)

### Q1: What is Terraform and why do we use it instead of the GCP Console?

**Answer:**
Terraform is an Infrastructure as Code (IaC) tool. Instead of clicking through the GCP
Console, we define resources in code files (HCL). Benefits:

- **Version control**: Infrastructure changes are tracked in Git, just like application code.
- **Reproducibility**: Run the same code to create identical environments.
- **Collaboration**: Multiple engineers can review infrastructure changes via pull requests.
- **Automation**: CI/CD pipelines can automatically apply infrastructure changes.
- **Documentation**: The code itself documents what infrastructure exists.

### Q2: What is the difference between `terraform plan` and `terraform apply`?

**Answer:**
- `terraform plan` shows what Terraform WOULD do without making any changes. It is a dry run
  that compares your configuration to the current state and shows additions, modifications,
  and deletions.
- `terraform apply` actually executes the changes against the cloud provider APIs.

Best practice: Always run `plan` first, review the output, then `apply`.

### Q3: What is a GKE cluster? How is it different from vanilla Kubernetes?

**Answer:**
GKE (Google Kubernetes Engine) is Google's managed Kubernetes service. The key difference
from self-managed Kubernetes:

- **Control plane is managed**: Google runs the API server, etcd, scheduler, and controller
  manager. You do not manage, patch, or backup these components.
- **Automatic upgrades**: GKE can automatically upgrade the control plane and nodes.
- **Integration with GCP**: Native integration with Cloud Load Balancing, Cloud IAM,
  Cloud Logging, Cloud Monitoring, etc.
- **SLA**: 99.95% uptime SLA for regional clusters (no SLA for self-managed K8s).

### Q4: What is a Terraform state file?

**Answer:**
The state file is a JSON file that maps your Terraform configuration to real-world resources.
It stores:

- Resource IDs (so Terraform knows which GCP resources it created).
- Resource attributes (so Terraform can detect drift).
- Dependencies between resources (so Terraform knows the order to create/destroy).

For team work, state is stored remotely in GCS (Google Cloud Storage) with locking to prevent
concurrent modifications.

### Q5: What are Terraform variables and how do you pass values to them?

**Answer:**
Variables parameterize Terraform configurations. You can pass values via:

1. `-var` flag: `terraform apply -var="project_id=my-project"`
2. `-var-file` flag: `terraform apply -var-file="prod.tfvars"`
3. Environment variables: `export TF_VAR_project_id=my-project`
4. `terraform.tfvars` file (auto-loaded)
5. Interactive prompt (if no default and no value provided)

### Q6: What is a VPC in GCP?

**Answer:**
A Virtual Private Cloud (VPC) is a virtual network in GCP. It provides:

- Isolated networking for your resources.
- Subnets in specific regions for IP address management.
- Firewall rules to control traffic.
- Routes to direct traffic between networks.

GKE clusters run inside a VPC. The VPC defines the IP address ranges for nodes, pods,
and services.

### Q7: What does `terraform init` do?

**Answer:**
`terraform init` initializes a Terraform working directory:

1. Downloads provider plugins (e.g., the Google provider).
2. Configures the backend (e.g., GCS for remote state).
3. Downloads child modules (if any).
4. Creates the `.terraform` directory and `.terraform.lock.hcl` lock file.

You must run `terraform init` before any other Terraform command, and again whenever
you change providers, backend configuration, or module sources.

---

## Mid Level (2-5 years)

### Q8: Explain the difference between a VPC-native and a routes-based GKE cluster.

**Answer:**
**Routes-based** (legacy): Pods get IPs from a cluster-internal CIDR. GCP creates custom
routes to forward pod traffic to the correct node. Pods are NOT directly routable from
outside the cluster network.

**VPC-native** (recommended): Pods get IPs from a secondary IP range (alias IPs) on the
subnet. Pods are directly routable within the VPC. This enables:
- VPC firewall rules targeting pod IPs.
- Cloud NAT for pod outbound traffic.
- VPC peering for cross-VPC pod communication.
- Required for private clusters and Workload Identity.

### Q9: What is Workload Identity and why is it important?

**Answer:**
Workload Identity maps a Kubernetes ServiceAccount to a GCP Service Account, allowing pods
to authenticate to GCP APIs without service account key files.

Why it matters:
- **No key files**: Eliminates the security risk of leaked JSON key files.
- **Automatic rotation**: Tokens are short-lived and automatically refreshed.
- **Least privilege**: Each application gets only the GCP permissions it needs.
- **Auditability**: API calls are logged under the GCP Service Account.

Setup requires: cluster-level config, node pool config, GCP SA, IAM binding, K8s SA annotation.

### Q10: How do you manage Terraform state for multiple environments?

**Answer:**
Use separate state files per environment with different GCS prefixes:

```hcl
# dev
terraform { backend "gcs" { bucket = "state-bucket"; prefix = "gke/dev" } }

# prod
terraform { backend "gcs" { bucket = "state-bucket"; prefix = "gke/prod" } }
```

Each environment has its own directory with its own `main.tf`, `variables.tf`, and
`terraform.tfvars`. This ensures:
- Independent plan/apply cycles.
- No risk of accidentally modifying production from a dev operation.
- Different IAM permissions per environment.

### Q11: What happens when you change a ForceNew attribute in Terraform?

**Answer:**
ForceNew attributes cannot be updated in-place. Changing them causes Terraform to
destroy the existing resource and create a new one. Examples in GKE:

- Changing cluster `name` or `location` destroys the entire cluster.
- Changing node pool `name` destroys the node pool.
- Changing `network` or `subnetwork` destroys the cluster.

This is dangerous in production. Always review `terraform plan` for `# forces replacement`
annotations. Use `lifecycle { create_before_destroy = true }` when appropriate.

### Q12: Explain GKE release channels.

**Answer:**
Release channels automate Kubernetes version management:

| Channel | Speed | Use Case |
|---------|-------|----------|
| RAPID | Newest versions, earliest patches | Development, testing |
| REGULAR | 2-3 months behind RAPID | Most production workloads |
| STABLE | 2-3 months behind REGULAR | Risk-averse production |

With release channels, GKE automatically upgrades the control plane and can auto-upgrade
nodes within maintenance windows. You trade control for reduced operational burden.

### Q13: What is `terraform import` and when do you use it?

**Answer:**
`terraform import` brings an existing resource under Terraform management by adding it
to the state file. Use cases:

- Migrating manually-created infrastructure to Terraform.
- Recovering from a state file loss.
- Adopting resources created by another tool.

```bash
terraform import google_container_cluster.primary \
  projects/my-project/locations/us-central1/clusters/my-cluster
```

Important: `import` only adds to state. You must also write the corresponding HCL
configuration, or the next `terraform plan` will show the resource as needing to be destroyed.

### Q14: How do you handle secrets in Terraform?

**Answer:**
Several approaches:
1. **Mark variables as sensitive**: `sensitive = true` redacts values in output.
2. **Use GCP Secret Manager**: Store secrets there, reference via data source.
3. **Never commit secrets to Git**: Use `.gitignore` for `*.tfvars` files with secrets.
4. **State encryption**: Encrypt the GCS state bucket with Cloud KMS.
5. **Application-layer encryption**: Use `database_encryption` on GKE clusters.

---

## Senior Level (5-8 years)

### Q15: Design a production GKE architecture for a multi-team organization.

**Answer:**
Key decisions:
- **Cluster topology**: One cluster per environment (dev/staging/prod) or one per team.
  For most organizations, shared clusters with namespace isolation are cost-effective.
- **Networking**: VPC-native, private cluster, Dataplane V2 for network policy enforcement.
- **Identity**: Workload Identity for all applications, one GCP SA per application.
- **Multi-tenancy**: Namespace per team, ResourceQuotas, NetworkPolicies, RBAC.
- **Scaling**: HPA per deployment, Cluster Autoscaler per node pool, separate spot node pool
  for batch workloads.
- **Observability**: Managed Prometheus with Grafana, Cloud Logging, SLO-based alerting.
- **Cost**: Spot VMs for stateless workloads, CUDs for baseline capacity, GKE cost allocation
  by namespace.

### Q16: Explain the Terraform dependency graph and how it affects parallel execution.

**Answer:**
Terraform builds a DAG (Directed Acyclic Graph) of all resources. Resources with no
dependencies are created in parallel (default parallelism: 10). Dependencies are either:

- **Implicit**: Resource A references an attribute of Resource B.
- **Explicit**: `depends_on = [resource_b]`

The graph determines:
- **Creation order**: Resources are created leaf-to-root.
- **Destruction order**: Resources are destroyed root-to-leaf.
- **Parallelism**: Independent branches execute simultaneously.

For GKE, the typical chain is: API enablement -> VPC -> Subnet -> Cluster -> Node Pool -> Helm releases.

### Q17: How would you implement a blue-green deployment for GKE node pool upgrades?

**Answer:**
```hcl
resource "google_container_node_pool" "general" {
  upgrade_settings {
    strategy = "BLUE_GREEN"
    blue_green_settings {
      node_pool_soak_duration = "3600s"  # Soak for 1 hour
      standard_rollout_policy {
        batch_percentage    = 0.5   # Upgrade 50% at a time
        batch_soak_duration = "300s"  # Wait 5 min between batches
      }
    }
  }
}
```

Blue-green creates a complete new set of nodes, migrates workloads, soaks for the configured
duration to verify stability, then deletes old nodes. This is safer than surge upgrades for
critical workloads.

### Q18: How do you handle Terraform provider version upgrades across a team?

**Answer:**
1. **Lock file**: Commit `.terraform.lock.hcl` to Git. This ensures all team members
   use identical provider versions.
2. **Version constraints**: Use `~>` (pessimistic constraint) to allow patch updates
   but prevent major version jumps: `version = "~> 5.10"`.
3. **Upgrade process**: Create a PR that updates the constraint, runs `terraform init -upgrade`,
   commits the updated lock file, and runs `terraform plan` to check for breaking changes.
4. **Staged rollout**: Upgrade dev first, then staging, then prod.

### Q19: When should you use `count` vs `for_each` in Terraform?

**Answer:**
**`count`**: When you need N identical copies. Indexed by number (0, 1, 2...).
Removing an item from the middle causes all subsequent items to shift, triggering recreation.

**`for_each`**: When each instance is unique, identified by a key. Removing an item
only affects that specific instance. Preferred for most use cases.

```hcl
# BAD: count for named resources
resource "google_container_node_pool" "pools" {
  count = length(var.pool_names)
  name  = var.pool_names[count.index]
  # Removing pool_names[0] recreates ALL pools!
}

# GOOD: for_each for named resources
resource "google_container_node_pool" "pools" {
  for_each = var.node_pools
  name     = each.key
  # Removing one pool only affects that pool.
}
```

---

## Staff Level (8+ years)

### Q20: How would you architect Terraform for an organization with 50+ GCP projects?

**Answer:**
- **Module registry**: Internal Terraform module registry (or Git-based with tags) for
  standardized, versioned infrastructure components.
- **Platform team**: Central team owns modules; product teams consume them.
- **Policy enforcement**: OPA/Rego policies in CI/CD to enforce security standards
  (all clusters must have Workload Identity, private nodes, etc.).
- **State management**: One GCS bucket per project (or per team) with IAM for state access.
- **Workspace structure**: Separate repos for platform infra vs. application infra.
- **Drift detection**: Scheduled `terraform plan` runs to detect manual changes.
- **Cost governance**: Infracost in CI/CD, budget alerts per project, CUD management.
- **Blast radius**: Limit each Terraform state to ~50-100 resources to reduce risk.

### Q21: How do you handle breaking changes in upstream Terraform modules?

**Answer:**
1. **Semantic versioning**: Modules use semver. Breaking changes require a major version bump.
2. **Migration guides**: Document state moves, import commands, and configuration changes.
3. **Compatibility layers**: When possible, maintain backward compatibility via optional variables.
4. **Staged migration**: Provide a transition period where both old and new interfaces work.
5. **Automated migration**: Provide scripts that run `terraform state mv` commands.
6. **Integration tests**: Run Terratest against the new version before releasing.

### Q22: Explain how you would implement GitOps for GKE with Terraform.

**Answer:**
Two-layer GitOps:

**Layer 1: Infrastructure (Terraform)**
- Git repo contains Terraform code for VPC, GKE, IAM.
- CI/CD pipeline runs `terraform plan` on PR, `terraform apply` on merge to main.
- Changes are reviewed, approved, and audited via Git history.

**Layer 2: Application (Flux/ArgoCD)**
- Separate Git repo contains Kubernetes manifests or Helm values.
- Flux/ArgoCD runs inside the GKE cluster and reconciles desired state.
- Application deployments are independent of infrastructure changes.

Terraform manages the cluster lifecycle. Flux/ArgoCD manages what runs on the cluster.
This separation ensures infrastructure changes do not require redeploying applications.

### Q23: How do you manage Terraform at scale when `terraform plan` takes 30+ minutes?

**Answer:**
Strategies to reduce plan time:
1. **Split state**: Break monolithic state into smaller, focused states (networking, compute, addons).
2. **Skip refresh**: Use `-refresh=false` during development, `-refresh-only` for drift detection.
3. **Target**: Use `-target=module.gke` to plan only what you are changing.
4. **Parallelism**: Increase `-parallelism=20` (watch for API rate limits).
5. **Provider caching**: Use `TF_PLUGIN_CACHE_DIR` to avoid re-downloading providers.
6. **Speculative plans**: Run plans asynchronously in CI/CD and cache results.

---

## GKE-Specific Architecture Questions

### Q24: Explain the difference between GKE Autopilot and Standard mode.

**Answer:**
**Standard**: You manage node pools, machine types, scaling configuration, node security.
You pay for the full node regardless of utilization.

**Autopilot**: Google manages everything at the node level. You only deploy pods.
You pay per pod (CPU/memory requested). Autopilot automatically enables all security
best practices (Workload Identity, Shielded Nodes, Secure Boot, COS).

Choose Autopilot when: you want minimal operational overhead, do not need privileged containers,
and your workloads fit standard patterns.

Choose Standard when: you need DaemonSets, privileged containers, specific machine types,
GPU workloads with custom configurations, or HostNetwork access.

### Q25: How does GKE Dataplane V2 differ from the default networking?

**Answer:**
Default networking uses kube-proxy (iptables or IPVS) for service routing and requires
a separate CNI plugin (Calico) for network policy. Dataplane V2 replaces both with
eBPF programs running in the Linux kernel:

- **Performance**: eBPF programs are JIT-compiled and run in kernel space. No iptables
  chains to traverse, O(1) service routing vs O(n) iptables rules.
- **Network Policy**: Built-in enforcement without a separate Calico installation.
- **Observability**: Network flow logs via Hubble (Cilium's observability layer).
- **FQDN policies**: Can create network policies based on DNS names, not just IPs.

### Q26: What happens during a GKE master upgrade?

**Answer:**
For **regional clusters**: The control plane has 3 replicas across zones. During upgrade,
one replica is upgraded at a time. The API server remains available throughout. There may
be brief moments where the API server returns stale data as replicas catch up.

For **zonal clusters**: The single control plane replica is taken down, upgraded, and
brought back up. During this time (5-15 minutes), `kubectl` commands fail. Workloads
continue running but cannot be modified.

---

## GCP Networking Questions

### Q27: Explain how Cloud NAT works with GKE private clusters.

**Answer:**
Private GKE nodes have no public IPs and cannot reach the internet directly.
Cloud NAT provides outbound internet access by performing Source NAT (SNAT):

1. Pod sends packet to an internet IP.
2. Packet routes through the node to the Cloud Router.
3. Cloud NAT translates the source IP from the private IP to a public NAT IP.
4. Packet exits to the internet.
5. Response returns to the NAT IP and is translated back.

Key considerations:
- Each NAT IP provides 64,512 ports. Monitor for port exhaustion.
- Enable dynamic port allocation for GKE workloads with many connections.
- Cloud NAT is stateful: it tracks connection mappings.

### Q28: How do GCP firewall rules work with GKE?

**Answer:**
GCP firewall rules are applied at the VPC level and filter traffic to/from VMs (nodes).
For GKE, important rules include:

- **Master-to-node**: Allow TCP 443, 10250 from master CIDR to nodes (webhooks, kubelet API).
- **Health checks**: Allow traffic from Google health check ranges (35.191.0.0/16, etc.).
- **Internal**: Allow all traffic within the VPC (nodes, pods, services).
- **Ingress**: Allow HTTP/HTTPS from the internet to load balancer health checks.

With Dataplane V2, Kubernetes NetworkPolicies provide pod-level network filtering
on top of VPC firewall rules.

### Q29: Explain VPC peering in the context of GKE private clusters.

**Answer:**
When you create a private GKE cluster, Google creates a VPC peering connection between
your VPC and a Google-managed VPC that hosts the control plane. This peering:

- Uses a /28 CIDR block (e.g., 172.16.0.0/28) for the master's IP.
- Allows bidirectional communication between nodes and the control plane.
- Is automatically managed by GKE.
- Counts toward the VPC peering limit (25 peers per VPC by default).

If you also use VPC peering for other purposes (e.g., connecting to a shared services VPC),
remember that VPC peering is not transitive: peers of peers cannot communicate.

---

## GCP Security Questions

### Q30: What are the security best practices for a GKE production cluster?

**Answer:**
1. **Private cluster**: No public IPs on nodes.
2. **Workload Identity**: No service account key files.
3. **Dataplane V2**: Built-in network policy enforcement.
4. **Binary Authorization**: Only signed images can run.
5. **Shielded Nodes**: Verified boot integrity.
6. **KMS encryption**: Customer-managed keys for etcd encryption.
7. **Master authorized networks**: Restrict API server access.
8. **Release channels**: Automatic security patches.
9. **Pod Security Standards**: Enforce restricted security context.
10. **Network policies**: Default deny with explicit allow rules.
11. **Container scanning**: Scan images in Artifact Registry for CVEs.
12. **Least privilege IAM**: Minimal permissions for node and workload SAs.

### Q31: How would you audit who accessed a GKE cluster and what they did?

**Answer:**
Multiple audit layers:
1. **GKE audit logs**: Cloud Logging captures all Kubernetes API calls (Admin Activity
   and Data Access logs).
2. **IAM audit logs**: Track who authenticated and what role they used.
3. **VPC Flow Logs**: Network-level traffic logs.
4. **GKE Security Posture**: Dashboard showing cluster security compliance.

```
Cloud Logging query for API server access:
  resource.type="k8s_cluster"
  protoPayload.methodName="io.k8s.core.v1.pods.create"
  protoPayload.authenticationInfo.principalEmail="user@example.com"
```

---

## Terraform Deep Dive Questions

### Q32: Explain the Terraform state file locking mechanism with GCS.

**Answer:**
When Terraform begins a state-modifying operation, it creates a lock object in GCS
at `{prefix}/default.tflock`. This object contains the lock ID, operation type, user,
and timestamp. Other Terraform processes check for this lock before proceeding.

If the lock exists and is owned by another process, Terraform waits and retries.
If a process crashes, the lock becomes stale. Use `terraform force-unlock <ID>` to
remove it after confirming no other process is running.

GCS provides atomic object creation, ensuring only one process can acquire the lock.

### Q33: How does Terraform handle resource dependencies during destroy?

**Answer:**
Terraform reverses the dependency graph for destruction. If the creation order is:
VPC -> Subnet -> Cluster -> Node Pool

The destruction order is:
Node Pool -> Cluster -> Subnet -> VPC

This ensures dependent resources are removed before their dependencies. If Terraform
cannot determine the correct order (e.g., circular dependencies), it fails with an error.

The `dependencies` field in the state file stores these relationships explicitly,
ensuring correct ordering even if the configuration has been modified.

---

## Scenario-Based Questions

### Q34: Your GKE cluster is running out of pod IPs. What do you do?

**Answer:**
Immediate actions:
1. Check current IP usage: `kubectl get nodes -o wide` and count allocated pod CIDRs.
2. Reduce `max_pods_per_node` on future node pools to use smaller per-node allocations.
3. Add a new subnet with a larger secondary range and create a new node pool using it.

Long-term:
- Plan pod CIDRs with /14 (262K IPs) from the start.
- Use multi-pod CIDR (GKE feature) to add additional pod ranges to existing clusters.
- Monitor IP utilization with Cloud Monitoring alerts.

### Q35: A Terraform apply is stuck for 45 minutes. What do you do?

**Answer:**
1. Check if it is waiting for a GCP operation: `gcloud container operations list --filter="status=RUNNING"`.
2. Check if it is a timeout issue: GKE cluster creation can take 15+ minutes, node pool
   updates can take longer.
3. If the operation is genuinely stuck, check GCP Service Health Dashboard for outages.
4. If you need to cancel: Ctrl+C Terraform (it will attempt to graceful cancel).
5. After cancellation, check state consistency with `terraform plan`.
6. If state is corrupted, use `terraform state` commands to repair.

### Q36: Your team is deploying to production and discovers the Terraform state is locked by a CI/CD job that ran 3 hours ago. What do you do?

**Answer:**
1. Check if the CI/CD job is still running (check pipeline dashboard).
2. If the job crashed/timed out, verify no active Terraform process exists.
3. Run `terraform force-unlock <lock-id>` to release the stale lock.
4. Run `terraform plan` to verify state consistency before applying.
5. Post-mortem: Add CI/CD timeout limits and alerts for long-running Terraform jobs.

---

## System Design Questions

### Q37: Design a multi-region GKE deployment for a globally distributed application.

**Answer:**

```
                    Global Load Balancer
                    (anycast IP)
                          |
              +-----------+-----------+
              |                       |
     +--------v--------+    +--------v--------+
     | us-central1      |    | europe-west1    |
     | GKE Cluster      |    | GKE Cluster     |
     | - Regional       |    | - Regional      |
     | - Private nodes  |    | - Private nodes |
     | - 3 zones        |    | - 3 zones       |
     +---------+--------+    +--------+--------+
               |                       |
     +---------v--------+    +--------v--------+
     | Cloud SQL        |    | Cloud SQL       |
     | (regional HA)    |    | (regional HA)   |
     | - Primary        |    | - Read replica  |
     +------------------+    +-----------------+
```

Key design decisions:
- **Traffic routing**: Global HTTP(S) Load Balancer with URL maps.
- **Data replication**: Cloud SQL cross-region read replicas or Cloud Spanner for global writes.
- **State**: Each region's Terraform state is independent.
- **Failover**: Health checks detect region failures; traffic shifts automatically.
- **DNS**: Cloud DNS with geolocation routing policies.

### Q38: Design a cost-optimized GKE platform for a startup.

**Answer:**
- **Cluster**: Single regional cluster in one region (not multi-region).
- **Nodes**: E2-medium Spot VMs for non-critical workloads, single on-demand node for system pods.
- **Autoscaling**: Aggressive CA (min 1, max 10), HPA on all deployments.
- **Namespaces**: One per service, ResourceQuotas to prevent runaway costs.
- **Monitoring**: GKE Managed Prometheus (included), no separate Datadog/New Relic.
- **Ingress**: GKE Ingress with Google-managed certs (free).
- **Storage**: Standard PDs (not SSD) for non-critical storage.
- **Estimated cost**: $200-400/month for a small production workload.

---

## Tips for Interview Success

### Before the Interview

1. **Build something**: Deploy this project to a real GCP environment. Nothing beats hands-on experience.
2. **Break things**: Intentionally cause failures (IP exhaustion, WI misconfiguration) and fix them.
3. **Read the docs**: Google's GKE documentation is excellent.
4. **Practice terraform plan**: Read plan output fluently -- interviewers will show you plans.

### During the Interview

1. **Think out loud**: Explain your reasoning, not just the answer.
2. **Start high-level**: Give the overview first, then drill into details if asked.
3. **Mention trade-offs**: Every decision has trade-offs. Acknowledge them.
4. **Use real numbers**: Know approximate costs, IP ranges, timeouts.
5. **Draw diagrams**: For architecture questions, sketch the components and connections.

### Key Numbers to Know

```
GKE cluster creation time:     10-15 minutes
Node pool creation time:       5-10 minutes
Default pods per node:         110
Default parallelism:           10
VPC peering limit:             25 per VPC
Max nodes per cluster:         15,000
Max pods per cluster:          200,000
Max services per cluster:      10,000
GKE free tier:                 1 zonal cluster (control plane free)
Regional cluster SLA:          99.95%
Spot VM discount:              60-91%
CUD discount (1 year):         20%
CUD discount (3 year):         57%
```

### Concepts You Must Know Cold

| Concept | Why |
|---------|-----|
| VPC-native networking | Asked in every GKE interview |
| Workload Identity | The #1 GKE security feature |
| Private clusters | Standard for production |
| Terraform state | Core to every Terraform question |
| HPA/CA/VPA/NAP | Scaling is always discussed |
| Release channels | Operations and upgrade strategy |
| Dataplane V2 | Modern GKE networking |
| ForceNew attributes | Critical for safe Terraform operations |

---

## Summary

This interview guide covers questions from junior to staff level across four domains:

| Domain | Key Topics |
|--------|-----------|
| Terraform | State, modules, providers, ForceNew, locking |
| GKE | Workload Identity, private clusters, Dataplane V2, autoscaling |
| GCP Networking | VPC-native, Cloud NAT, firewall rules, VPC peering |
| GCP Security | IAM, KMS, Binary Authorization, audit logging |

Prepare by building real infrastructure, breaking it, and fixing it. The best interview
answers come from production experience.
