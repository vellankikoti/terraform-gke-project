# Visual Explanations: ASCII Diagrams for GKE Architecture

## Table of Contents
1. [GCP Networking Architecture](#gcp-networking-architecture)
2. [GKE Cluster Internals with Dataplane V2](#gke-cluster-internals-with-dataplane-v2)
3. [Workload Identity Flow](#workload-identity-flow)
4. [VPC-Native Networking with Secondary Ranges](#vpc-native-networking-with-secondary-ranges)
5. [Cloud NAT Flow](#cloud-nat-flow)
6. [Private Cluster Architecture](#private-cluster-architecture)
7. [GKE Autoscaling Layers](#gke-autoscaling-layers)
8. [Terraform Module Dependency Graph](#terraform-module-dependency-graph)
9. [CI/CD Pipeline Flow](#cicd-pipeline-flow)
10. [GKE Node Architecture](#gke-node-architecture)
11. [Multi-Environment Architecture](#multi-environment-architecture)
12. [Request Flow: Internet to Pod](#request-flow-internet-to-pod)

---

## GCP Networking Architecture

### VPC and Subnet Layout for GKE

```
+------------------------------------------------------------------+
|                        GCP Project                                |
|                                                                   |
|  +------------------------------------------------------------+  |
|  |                      VPC Network                            |  |
|  |                   (my-project-prod-vpc)                     |  |
|  |                                                             |  |
|  |  +------------------+  +------------------+                 |  |
|  |  | us-central1      |  | us-east1         |                 |  |
|  |  | Subnet           |  | Subnet           |                 |  |
|  |  |                  |  | (future region)   |                 |  |
|  |  | Primary Range:   |  |                   |                 |  |
|  |  | 10.0.0.0/20      |  | 10.1.0.0/20      |                 |  |
|  |  | (Node IPs)       |  | (Node IPs)       |                 |  |
|  |  |                  |  |                   |                 |  |
|  |  | Secondary:       |  | Secondary:        |                 |  |
|  |  | pods:            |  | pods:             |                 |  |
|  |  |  10.4.0.0/14     |  |  10.12.0.0/14     |                |  |
|  |  | services:        |  | services:         |                 |  |
|  |  |  10.8.0.0/20     |  |  10.16.0.0/20     |                |  |
|  |  +------------------+  +------------------+                 |  |
|  |                                                             |  |
|  |  +-------------------+    +-------------------+             |  |
|  |  | Cloud Router      |    | Cloud NAT         |             |  |
|  |  | (BGP routing)     |--->| (outbound internet)|            |  |
|  |  +-------------------+    +-------------------+             |  |
|  |                                                             |  |
|  |  +-------------------+    +-------------------+             |  |
|  |  | Firewall Rules    |    | Cloud DNS         |             |  |
|  |  | - allow-internal  |    | (private zones)   |             |  |
|  |  | - allow-health-ck |    |                   |             |  |
|  |  | - allow-master    |    |                   |             |  |
|  |  | - deny-all        |    |                   |             |  |
|  |  +-------------------+    +-------------------+             |  |
|  +------------------------------------------------------------+  |
+------------------------------------------------------------------+
```

### IP Address Planning Table

```
+-------------------+------------------+----------+------------------+
| Range             | CIDR             | IPs      | Purpose          |
+-------------------+------------------+----------+------------------+
| Node Primary      | 10.0.0.0/20      | 4,096    | GKE node IPs     |
| Pod Secondary     | 10.4.0.0/14      | 262,144  | Pod IPs          |
| Service Secondary | 10.8.0.0/20      | 4,096    | ClusterIP SVCs   |
| Master Peering    | 172.16.0.0/28    | 16       | Control plane     |
+-------------------+------------------+----------+------------------+
| Total IPs         |                  | 270,272  |                  |
+-------------------+------------------+----------+------------------+
```

---

## GKE Cluster Internals with Dataplane V2

```
+------------------------------------------------------------------+
|                    GKE Cluster (Regional)                         |
|                                                                   |
|  +-----------------------------+                                  |
|  |     Control Plane           |                                  |
|  |  (Google-managed VPC)       |                                  |
|  |                             |                                  |
|  |  +--------+  +--------+    |                                  |
|  |  | API    |  | etcd   |    |  VPC Peering                     |
|  |  | Server |  | (3x)   |    |<-------------+                   |
|  |  +--------+  +--------+    |              |                   |
|  |  +--------+  +--------+    |              |                   |
|  |  | Sched  |  | Ctrl   |    |              |                   |
|  |  | uler   |  | Mgr    |    |              |                   |
|  |  +--------+  +--------+    |              |                   |
|  +-----------------------------+              |                   |
|                                               |                   |
|  +--------------------------------------------+--+               |
|  |              Worker Nodes (Your VPC)           |               |
|  |                                                |               |
|  |  +------------------------------------------+ |               |
|  |  | Node (us-central1-a)                     | |               |
|  |  |                                          | |               |
|  |  | +----------+  +----------+  +----------+| |               |
|  |  | | Pod      |  | Pod      |  | Pod      || |               |
|  |  | | (app-1)  |  | (app-2)  |  | (app-3)  || |               |
|  |  | | 10.4.0.5 |  | 10.4.0.6 |  | 10.4.0.7 || |               |
|  |  | +----------+  +----------+  +----------+| |               |
|  |  |                                          | |               |
|  |  | +--------------------------------------+ | |               |
|  |  | | Dataplane V2 (Cilium eBPF)           | | |               |
|  |  | |                                      | | |               |
|  |  | | - Service routing (replaces kube-proxy)| |               |
|  |  | | - Network Policy enforcement         | | |               |
|  |  | | - Load balancing (XDP/eBPF)          | | |               |
|  |  | | - Observability (Hubble)             | | |               |
|  |  | +--------------------------------------+ | |               |
|  |  |                                          | |               |
|  |  | +----------------+  +------------------+ | |               |
|  |  | | kubelet        |  | containerd       | | |               |
|  |  | | (node agent)   |  | (container       | | |               |
|  |  | |                |  |  runtime)         | | |               |
|  |  | +----------------+  +------------------+ | |               |
|  |  +------------------------------------------+ |               |
|  |                                                |               |
|  |  +------------------------------------------+ |               |
|  |  | Node (us-central1-b)                     | |               |
|  |  | (similar structure)                       | |               |
|  |  +------------------------------------------+ |               |
|  |                                                |               |
|  |  +------------------------------------------+ |               |
|  |  | Node (us-central1-f)                     | |               |
|  |  | (similar structure)                       | |               |
|  |  +------------------------------------------+ |               |
|  +------------------------------------------------+               |
+------------------------------------------------------------------+
```

### Dataplane V2 Packet Flow

```
Pod A (10.4.0.5)                          Pod B (10.4.1.8)
  |                                          ^
  | 1. App sends packet                     | 6. Packet delivered
  v                                          |
+------------------+                   +------------------+
| eBPF program     |                   | eBPF program     |
| (tc/XDP hook)    |                   | (tc/XDP hook)    |
|                  |                   |                  |
| 2. Service       |                   | 5. Policy check  |
|    resolution    |                   |    (allowed?)    |
|    (if ClusterIP)|                   |                  |
|                  |                   |                  |
| 3. Network       |                   |                  |
|    Policy check  |                   |                  |
+--------+---------+                   +--------+---------+
         |                                      ^
         | 4. Direct routing via VPC             |
         | (no encapsulation needed              |
         |  in VPC-native mode)                  |
         +--------------------------------------+
              Linux kernel networking stack
```

---

## Workload Identity Flow

```
+------------------------------------------------------------------+
|  GKE Node                                                         |
|                                                                   |
|  +----------------------------+                                   |
|  | Pod                        |                                   |
|  | K8s SA: "my-app"           |                                   |
|  | Namespace: "production"    |                                   |
|  |                            |                                   |
|  | 1. App calls GCP client    |                                   |
|  |    library (e.g., Storage) |                                   |
|  |         |                  |                                   |
|  |         v                  |                                   |
|  | 2. Client requests token   |                                   |
|  |    from metadata server    |                                   |
|  +--------+-------------------+                                   |
|            |                                                      |
|            | HTTP: metadata.google.internal                       |
|            v                                                      |
|  +----------------------------+                                   |
|  | GKE Metadata Server        |                                   |
|  | (runs on each node as      |                                   |
|  |  DaemonSet: gke-metadata-  |                                   |
|  |  server)                   |                                   |
|  |                            |                                   |
|  | 3. Intercepts request      |                                   |
|  |    (instead of Compute     |                                   |
|  |     Engine metadata)       |                                   |
|  |         |                  |                                   |
|  +---------|------------------+                                   |
+------------|------------------------------------------------------+
             |
             | 4. Exchange K8s token for GCP token
             v
+----------------------------+     +----------------------------+
| Google Security Token      |     | Google IAM                 |
| Service (STS)              |     |                            |
|                            |     | 6. Validate binding:       |
| 5. Verify:                 |---->|    project.svc.id.goog     |
|    - K8s SA identity       |     |    [production/my-app]     |
|    - Cluster identity      |     |    has workloadIdentity    |
|    - Workload pool         |     |    User on GCP SA          |
+----------------------------+     +----------------------------+
                                                |
                                                | 7. Return scoped
                                                |    access token
                                                v
                                   +----------------------------+
                                   | GCP Service Account        |
                                   | my-app@project.iam.        |
                                   |   gserviceaccount.com      |
                                   |                            |
                                   | Roles:                     |
                                   |  - storage.objectViewer    |
                                   |  - pubsub.publisher        |
                                   +----------------------------+
                                                |
                                                | 8. Pod receives
                                                |    access token
                                                v
                                   +----------------------------+
                                   | GCP APIs                   |
                                   | (Storage, Pub/Sub, etc.)   |
                                   |                            |
                                   | 9. Pod makes authenticated |
                                   |    API calls               |
                                   +----------------------------+
```

### Workload Identity IAM Binding Summary

```
Kubernetes ServiceAccount          GCP Service Account
  name: "my-app"        <-------->  my-app@project.iam.gserviceaccount.com
  namespace: "production"

Binding (on the GCP SA):
  role: roles/iam.workloadIdentityUser
  member: serviceAccount:PROJECT.svc.id.goog[production/my-app]

Annotation (on the K8s SA):
  iam.gke.io/gcp-service-account: my-app@project.iam.gserviceaccount.com
```

---

## VPC-Native Networking with Secondary Ranges

```
+------------------------------------------------------------------+
|  GKE Subnet: 10.0.0.0/20                                         |
|                                                                   |
|  Node 1: 10.0.0.2                                                 |
|  +--------------------------------------------------------------+ |
|  | Primary NIC: 10.0.0.2                                        | |
|  |                                                               | |
|  | Alias IP Range (pods): 10.4.0.0/24                           | |
|  | +----------+ +----------+ +----------+ +----------+          | |
|  | | Pod      | | Pod      | | Pod      | | Pod      |          | |
|  | | 10.4.0.2 | | 10.4.0.3 | | 10.4.0.4 | | 10.4.0.5 |         | |
|  | +----------+ +----------+ +----------+ +----------+          | |
|  +--------------------------------------------------------------+ |
|                                                                   |
|  Node 2: 10.0.0.3                                                 |
|  +--------------------------------------------------------------+ |
|  | Primary NIC: 10.0.0.3                                        | |
|  |                                                               | |
|  | Alias IP Range (pods): 10.4.1.0/24                           | |
|  | +----------+ +----------+ +----------+                       | |
|  | | Pod      | | Pod      | | Pod      |                       | |
|  | | 10.4.1.2 | | 10.4.1.3 | | 10.4.1.4 |                      | |
|  | +----------+ +----------+ +----------+                       | |
|  +--------------------------------------------------------------+ |
|                                                                   |
|  Node 3: 10.0.0.4                                                 |
|  +--------------------------------------------------------------+ |
|  | Primary NIC: 10.0.0.4                                        | |
|  |                                                               | |
|  | Alias IP Range (pods): 10.4.2.0/24                           | |
|  | +----------+ +----------+                                    | |
|  | | Pod      | | Pod      |                                    | |
|  | | 10.4.2.2 | | 10.4.2.3 |                                    | |
|  | +----------+ +----------+                                    | |
|  +--------------------------------------------------------------+ |
|                                                                   |
|  Service CIDR: 10.8.0.0/20 (virtual, not on any NIC)             |
|  +--------------------------------------------------------------+ |
|  | ClusterIP Services:                                           | |
|  | kubernetes.default.svc   -> 10.8.0.1                         | |
|  | my-app.prod.svc          -> 10.8.0.42                        | |
|  | redis.cache.svc          -> 10.8.1.15                        | |
|  +--------------------------------------------------------------+ |
+------------------------------------------------------------------+
```

### How Pod-to-Pod Communication Works (VPC-Native)

```
Pod A (10.4.0.2) on Node 1       Pod B (10.4.2.3) on Node 3
  |                                    ^
  | 1. Send packet to 10.4.2.3        | 5. Deliver to Pod B
  v                                    |
+----------+                     +----------+
| Node 1   |                     | Node 3   |
| NIC      | 2. Alias IP:       | NIC      |
| 10.0.0.2 |    10.4.0.0/24     | 10.0.0.4 |
+----+-----+    recognizes       +----+-----+
     |          packet as local        ^
     |          to this VPC            |
     |                                 |
     | 3. VPC routing:                 | 4. VPC delivers to
     |    10.4.2.0/24 is alias         |    Node 3 (alias range
     |    range of Node 3              |    10.4.2.0/24)
     +-----------> VPC Network --------+

No encapsulation! No overlay! Direct VPC routing.
```

---

## Cloud NAT Flow

```
+------------------------------------------------------------------+
|  GKE Private Cluster                                              |
|                                                                   |
|  +----------------------------+                                   |
|  | Pod (10.4.0.5)             |                                   |
|  | Wants to reach:            |                                   |
|  | api.github.com:443         |                                   |
|  +--------+-------------------+                                   |
|           |                                                       |
|           | 1. Pod sends packet                                   |
|           |    src: 10.4.0.5:34567                                |
|           |    dst: 140.82.121.3:443                               |
|           v                                                       |
|  +----------------------------+                                   |
|  | Node (10.0.0.2)            |                                   |
|  | No public IP               |                                   |
|  +--------+-------------------+                                   |
|           |                                                       |
|           | 2. Packet reaches Cloud Router                        |
|           v                                                       |
|  +----------------------------+                                   |
|  | Cloud Router               |                                   |
|  | (BGP routing)              |                                   |
|  +--------+-------------------+                                   |
|           |                                                       |
|           | 3. NAT translation                                    |
|           v                                                       |
|  +----------------------------+                                   |
|  | Cloud NAT                  |                                   |
|  |                            |                                   |
|  | SNAT:                      |                                   |
|  | src: 10.4.0.5:34567        |                                   |
|  |  -> 34.123.45.67:50123     |                                   |
|  |                            |                                   |
|  | (NAT IP: 34.123.45.67)    |                                   |
|  +--------+-------------------+                                   |
+-----------|-------------------------------------------------------+
            |
            | 4. Packet exits to internet
            |    src: 34.123.45.67:50123
            |    dst: 140.82.121.3:443
            v
     +------+------+
     |  Internet   |
     | (GitHub API)|
     +------+------+
            |
            | 5. Response returns
            |    src: 140.82.121.3:443
            |    dst: 34.123.45.67:50123
            v
     Cloud NAT reverses SNAT
            |
            | 6. Delivered to Pod
            |    src: 140.82.121.3:443
            |    dst: 10.4.0.5:34567
            v
     Pod receives response
```

### Cloud NAT Port Allocation

```
NAT IP: 34.123.45.67 (64,512 usable ports)

+-------------------------+------------------+
| Node                    | Allocated Ports   |
+-------------------------+------------------+
| Node 1 (10.0.0.2)      | 50000-50255      |
| Node 2 (10.0.0.3)      | 50256-50511      |
| Node 3 (10.0.0.4)      | 50512-50767      |
| ...                     | ...              |
+-------------------------+------------------+

With dynamic port allocation:
  min_ports_per_vm = 256
  max_ports_per_vm = 32768
  Ports are allocated on demand, reclaimed when idle.
```

---

## Private Cluster Architecture

```
+------------------------------------------------------------------+
|  Your GCP Project                                                 |
|                                                                   |
|  +-------------------------------+                                |
|  | Your VPC (10.0.0.0/20)       |                                |
|  |                               |                                |
|  |  +-------------------------+  |                                |
|  |  | GKE Nodes              |  |     VPC Peering                |
|  |  | (private IPs only)     |  |     (automatic)               |
|  |  |                        |  |          |                     |
|  |  | Node 1: 10.0.0.2      |  |          |                     |
|  |  | Node 2: 10.0.0.3      +--+----------+                     |
|  |  | Node 3: 10.0.0.4      |  |          |                     |
|  |  +------------------------+  |          |                     |
|  |                               |          |                     |
|  |  +------------------------+  |          |                     |
|  |  | Cloud NAT              |  |          |                     |
|  |  | (outbound internet)    |  |          |                     |
|  |  +------------------------+  |          |                     |
|  +-------------------------------+          |                     |
|                                              |                     |
+----------------------------------------------|---------------------+
                                               |
                         +---------------------+---+
                         | Google-Managed VPC       |
                         |                          |
                         | +----------------------+ |
                         | | GKE Control Plane    | |
                         | | (172.16.0.0/28)      | |
                         | |                      | |
                         | | API Server           | |
                         | | etcd                 | |
                         | | Scheduler            | |
                         | | Controller Manager   | |
                         | +----------------------+ |
                         |                          |
                         +--------------------------+

Access to API Server:
  +-----------------------------------------------------+
  | enable_private_endpoint = false:                     |
  |   Public IP  --> API Server (filtered by auth nets)  |
  |   Private IP --> API Server (via VPC peering)        |
  |                                                      |
  | enable_private_endpoint = true:                      |
  |   Public IP  --> BLOCKED                             |
  |   Private IP --> API Server (via VPC peering only)   |
  +-----------------------------------------------------+
```

---

## GKE Autoscaling Layers

```
+------------------------------------------------------------------+
|                    Autoscaling Decision Flow                       |
|                                                                   |
|  Load increases                                                   |
|       |                                                           |
|       v                                                           |
|  +---------------------------+                                    |
|  | Layer 1: HPA              |                                    |
|  | "Do I need more pods?"    |                                    |
|  |                           |                                    |
|  | CPU > 70%? --> Scale up   |                                    |
|  | replicas: 3 -> 6 -> 12   |                                    |
|  +--------+------------------+                                    |
|           |                                                       |
|           | More pods need to be scheduled                        |
|           v                                                       |
|  +---------------------------+                                    |
|  | Layer 2: VPA              |                                    |
|  | "Are pod requests right?" |                                    |
|  |                           |                                    |
|  | Actual usage: 500m CPU    |                                    |
|  | Request: 100m CPU         |                                    |
|  | --> Adjust to 500m CPU    |                                    |
|  +--------+------------------+                                    |
|           |                                                       |
|           | Pods need more resources than nodes have              |
|           v                                                       |
|  +---------------------------+                                    |
|  | Layer 3: Cluster          |                                    |
|  |   Autoscaler (CA)        |                                    |
|  | "Do I need more nodes?"   |                                    |
|  |                           |                                    |
|  | Pending pods exist        |                                    |
|  | --> Add nodes to pool     |                                    |
|  | nodes: 3 -> 5 -> 10      |                                    |
|  +--------+------------------+                                    |
|           |                                                       |
|           | No existing pool can fit the workload                 |
|           v                                                       |
|  +---------------------------+                                    |
|  | Layer 4: Node Auto-       |                                    |
|  |   Provisioning (NAP)     |                                    |
|  | "Do I need a new pool?"   |                                    |
|  |                           |                                    |
|  | GPU workload needs        |                                    |
|  | a2-highgpu-1g             |                                    |
|  | --> Create new node pool  |                                    |
|  +---------------------------+                                    |
|                                                                   |
+------------------------------------------------------------------+

Scale Down (reverse):
  NAP: Delete empty node pools
  CA:  Remove underutilized nodes (after 10min cool-down)
  VPA: Reduce resource requests
  HPA: Reduce replica count
```

---

## Terraform Module Dependency Graph

```
                        +-------------------+
                        |   Bootstrap       |
                        |   (run once)      |
                        |                   |
                        | - State bucket    |
                        | - API enablement  |
                        +--------+----------+
                                 |
                        +--------v----------+
                        |   VPC Module      |
                        |                   |
                        | - Network         |
                        | - Subnet          |
                        | - Cloud Router    |
                        | - Cloud NAT       |
                        | - Firewall rules  |
                        +--------+----------+
                                 |
                   +-------------+-------------+
                   |                           |
          +--------v----------+       +--------v----------+
          |   GKE Module      |       |   IAM Module      |
          |                   |       |                   |
          | - Cluster         |       | - Service accts   |
          | - Node pools      |       | - IAM bindings    |
          | - Release channel |       | - WI bindings     |
          +--------+----------+       +-------------------+
                   |
        +----------+----------+----------+
        |          |          |          |
   +----v---+ +---v----+ +--v-----+ +--v-----+
   | Ingress| | Cert   | |External| |Prometh |
   | NGINX  | | Manager| |DNS     | |eus     |
   +--------+ +--------+ +--------+ +----+---+
                                          |
                                     +----v---+
                                     |Grafana |
                                     +--------+
```

---

## CI/CD Pipeline Flow

```
Developer                  GitHub                    GCP
   |                         |                        |
   | 1. git push             |                        |
   +------------------------>|                        |
   |                         |                        |
   |              2. PR Created/Updated               |
   |                         |                        |
   |              3. GitHub Actions triggers           |
   |                         |                        |
   |              +----------v-----------+            |
   |              | Lint & Validate      |            |
   |              | - terraform fmt      |            |
   |              | - terraform validate |            |
   |              | - tflint             |            |
   |              | - trivy scan         |            |
   |              +----------+-----------+            |
   |                         |                        |
   |              +----------v-----------+            |
   |              | Workload Identity    |            |
   |              | Federation           +----------->|
   |              | (OIDC token exchange)|  4. Auth   |
   |              +----------+-----------+            |
   |                         |                        |
   |              +----------v-----------+            |
   |              | terraform plan       +----------->|
   |              | (per environment)    |  5. API    |
   |              +----------+-----------+    calls   |
   |                         |                        |
   |    6. Plan output       |                        |
   |    posted as PR comment |                        |
   |<------------------------+                        |
   |                         |                        |
   | 7. Approve & merge      |                        |
   +------------------------>|                        |
   |                         |                        |
   |              +----------v-----------+            |
   |              | terraform apply      +----------->|
   |              | (sequential:         |  8. Create |
   |              |  dev -> staging      |  resources |
   |              |  -> prod)            |            |
   |              +----------+-----------+            |
   |                         |                        |
   |              +----------v-----------+            |
   |              | Integration Tests    +----------->|
   |              | (Terratest)          |  9. Verify |
   |              +----------------------+            |
```

---

## Request Flow: Internet to Pod

```
User Browser
     |
     | 1. HTTPS request to app.example.com
     v
+----+----+
| Cloud   |  2. DNS resolves to
| DNS     |     Global LB IP
+---------+
     |
     v
+----+----+
| Google  |  3. TLS termination
| Global  |     (GKE Managed Cert)
| LB      |
| (L7)    |  4. Route based on
+---------+     Host/Path rules
     |
     | 5. Forward to NEG
     |    (Network Endpoint Group)
     v
+----+----+
| NEG     |  6. Direct pod-level
| (pod    |     load balancing
|  IPs)   |     (no kube-proxy!)
+---------+
     |
     | 7. Health-checked pod endpoint
     v
+----+----+
| Pod     |  8. Application processes
| 10.4.0.5|     request
+---------+
     |
     | 9. Response follows reverse path
     v
User sees the response
```

---

## Multi-Environment Architecture

```
+------------------------------------------------------------------+
|  GCP Organization                                                 |
|                                                                   |
|  +---------------------------+                                    |
|  | Project: mycompany-dev    |                                    |
|  |                           |                                    |
|  | VPC: dev-vpc              |                                    |
|  | GKE: dev-cluster          |                                    |
|  | Nodes: 1-3 (e2-medium)   |                                    |
|  | Spot: yes                 |                                    |
|  |                           |                                    |
|  | State: gs://state/gke/dev |                                    |
|  +---------------------------+                                    |
|                                                                   |
|  +---------------------------+                                    |
|  | Project: mycompany-staging|                                    |
|  |                           |                                    |
|  | VPC: staging-vpc          |                                    |
|  | GKE: staging-cluster      |                                    |
|  | Nodes: 2-5 (e2-standard-2)|                                   |
|  | Spot: mixed               |                                    |
|  |                           |                                    |
|  | State: gs://state/gke/stg |                                    |
|  +---------------------------+                                    |
|                                                                   |
|  +---------------------------+                                    |
|  | Project: mycompany-prod   |                                    |
|  |                           |                                    |
|  | VPC: prod-vpc             |                                    |
|  | GKE: prod-cluster         |                                    |
|  | Nodes: 3-20 (n2-standard-4)|                                  |
|  | Spot: only for batch      |                                    |
|  | Private cluster: yes      |                                    |
|  | Binary Auth: yes          |                                    |
|  |                           |                                    |
|  | State: gs://state/gke/prod|                                    |
|  +---------------------------+                                    |
+------------------------------------------------------------------+
```

---

## Summary

These diagrams illustrate the core architectural concepts:

| Diagram | Key Takeaway |
|---------|-------------|
| VPC Layout | Three IP ranges needed: nodes, pods, services |
| Cluster Internals | Control plane is Google-managed; Dataplane V2 replaces kube-proxy |
| Workload Identity | 6-step binding chain from K8s SA to GCP SA |
| VPC-Native | Pods get alias IPs, directly routable in the VPC |
| Cloud NAT | Required for private nodes; watch for port exhaustion |
| Private Cluster | Master lives in a separate Google-managed VPC |
| Autoscaling | Four layers: HPA -> VPA -> CA -> NAP |
| CI/CD | Workload Identity Federation for keyless authentication |

Next: [10-interview-questions.md](./10-interview-questions.md) - Interview Prep.
