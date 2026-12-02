# Secure AWS Network & EKS Infrastructure

![ci](https://github.com/<your-github-username>/aws-secure-eks-platform/actions/workflows/ci.yml/badge.svg)
![terraform](https://img.shields.io/badge/terraform-%E2%89%A5%201.10-7B42BC?logo=terraform)
![aws](https://img.shields.io/badge/AWS-EKS%20%7C%20RDS%20%7C%20VPC-FF9900?logo=amazonaws)
![kubernetes](https://img.shields.io/badge/kubernetes-1.35-326CE5?logo=kubernetes)

Terraform for a segmented AWS network that hosts an Amazon EKS cluster and an Amazon RDS for PostgreSQL database. Every layer from the subnets up is locked down, and the network connects to a peer VPC and to an on-prem network over IPsec.

It's written as reusable modules plus one environment (`envs/dev`). It can be planned, applied, verified and destroyed in a single sitting.

---

## Architecture

```mermaid
flowchart LR
  subgraph onprem["On-prem  192.168.0.0/16"]
    cgw["Customer gateway<br/>(VPN device)"]
    odns["On-prem DNS"]
  end

  subgraph aws["AWS  ap-south-1"]
    subgraph app["App VPC  10.10.0.0/16"]
      direction TB
      subgraph pub["Public tier  /24 per AZ"]
        igw["Internet Gateway"]
        nat["NAT Gateway"]
      end
      subgraph priv["Private tier  /20 per AZ"]
        eks["EKS managed node group<br/>(nodes + pods)"]
        cp["EKS control plane ENIs"]
        res["Route 53 Resolver<br/>in/out endpoints"]
      end
      subgraph db["Database tier  /24 per AZ  (no internet route)"]
        rds[("RDS PostgreSQL<br/>Multi-AZ")]
      end
      vgw["Virtual Private Gateway"]
    end

    subgraph shared["Shared-services VPC  10.20.0.0/16<br/>private only, no IGW/NAT"]
      tools["Tooling / monitoring"]
    end

    r53["Route 53 private zone<br/>platform.internal"]
  end

  internet(("Internet")) --- igw
  eks -- egress --> nat --> igw
  eks -- "5432 (SG→SG)" --> rds
  cgw <-. "IPsec x2 tunnels" .-> vgw
  vgw --- priv & db
  app <-- "VPC peering" --> shared
  tools -- 5432 --> rds
  r53 -. "db.platform.internal" .- app & shared
  odns <-. "conditional forwarding" .-> res
```

| Component | What it does | Where |
|---|---|---|
| **VPC + 3 subnet tiers** | Public (load balancers, NAT), private (EKS), database (RDS). Database tier has **no default route at all**. | `modules/network` |
| **IGW / NAT gateways** | Public ingress via IGW only. Private tier egress via NAT (one shared NAT for dev, one per AZ for HA). | `modules/network` |
| **Route tables** | One per private AZ so an AZ outage doesn't break egress in the other AZs. Peering and VPN routes are added only to the private and database tiers. | `modules/network`, `modules/vpc-peering`, `modules/site-to-site-vpn` |
| **Network ACLs** | Stateless tier-to-tier rules. The DB tier accepts only TCP 5432 from the app subnets and explicitly trusted networks. | `modules/network/nacl.tf` |
| **Security groups** | Stateful, least-privilege. RDS allows 5432 only from the EKS cluster SG (SG-to-SG reference, not a CIDR) plus named CIDRs. The default SG is stripped of all rules. | `modules/rds-postgres`, `modules/network` |
| **EKS** | Managed node groups in private subnets, KMS-encrypted secrets, IRSA, access entries, all control-plane logs, VPC CNI with NetworkPolicy enforcement. | `modules/eks` |
| **RDS PostgreSQL** | Multi-AZ, encrypted with a CMK, TLS forced, password generated and stored by RDS in Secrets Manager, Enhanced Monitoring. | `modules/rds-postgres` |
| **VPC peering** | App VPC ↔ shared-services VPC, with cross-VPC DNS resolution enabled. | `modules/vpc-peering` |
| **Site-to-Site VPN** | VGW + customer gateway, two IPsec tunnels limited to IKEv2/AES-256/SHA-2, tunnel logs, and a tunnel-down alarm. | `modules/site-to-site-vpn` |
| **Route 53** | Private hosted zone shared by both VPCs (`db.platform.internal`), plus optional Resolver endpoints for two-way DNS with on-prem. | `modules/dns` |

Design reasoning (CIDR plan, why each control exists, trade-offs): **[docs/architecture.md](docs/architecture.md)**
Security controls mapped to threats: **[docs/security.md](docs/security.md)**

---

## Defense in depth

A request from a pod to the database has to clear every one of these layers, and each is enforced separately:

```
Pod ── NetworkPolicy (allow-postgres-egress, label db-client=true)
     └─ Node / cluster security group
         └─ Private-tier NACL (egress)
             └─ Database-tier NACL (5432 from app subnets only)
                 └─ RDS security group (5432 from EKS cluster SG only)
                     └─ PostgreSQL (rds.force_ssl = 1)
```

`k8s/db-connectivity-check.yaml` exercises this whole path: DNS lookup through the private zone, then `pg_isready` against `db.platform.internal`.

---

## Repository layout

```
.
├── bootstrap/                 One-time S3 bucket for remote state (versioned, KMS, TLS-only)
├── modules/
│   ├── network/               VPC, 3 subnet tiers, IGW, NAT, route tables, NACLs, flow logs, S3 endpoint
│   ├── eks/                   Cluster, managed node groups, IAM, IRSA/OIDC, add-ons, access entries
│   ├── rds-postgres/          RDS instance, subnet group, SG, parameter group, KMS, monitoring
│   ├── vpc-peering/           Peering connection + routes on both sides
│   ├── site-to-site-vpn/      VGW, customer gateway, tunnels, route propagation, alarm
│   └── dns/                   Route 53 private zone, records, Resolver endpoints + forwarding rule
├── envs/dev/                  Wires the modules together for one environment
├── k8s/                       Sample workload: restricted namespace, NetworkPolicies, web app, DB check job
├── scripts/verify.sh          Post-deploy checks against the live account
├── docs/                      Architecture, security and operations notes
├── .github/workflows/ci.yml   fmt, validate, tflint, Checkov, kubeconform
└── Makefile
```

---

## Quick start

**Prerequisites:** AWS CLI v2 with credentials, Terraform ≥ 1.10, kubectl, jq.

```bash
# 1. Remote state bucket (once per account)
make bootstrap

# 2. Configure the environment
cd envs/dev
cp backend.hcl.example backend.hcl            # put the bucket name from step 1
cp terraform.tfvars.example terraform.tfvars  # set eks_api_allowed_cidrs to your IP/32
cd ../..

# 3. Provision (~20 min, mostly EKS and Multi-AZ RDS)
make init plan
make apply

# 4. Connect and deploy the sample workload
make kubeconfig
make deploy-app

# 5. Check that the security properties hold
make verify
```

> **Cost:** this creates billable resources (EKS control plane, EC2 nodes, NAT gateway, RDS, and the VPN if enabled). **Run `make destroy` when you're done.** See [docs/operations.md](docs/operations.md#cost) for a breakdown.

### Enabling the hybrid pieces

The VPN and hybrid DNS are off by default because they need a real on-prem endpoint and are billed hourly. To turn them on, set these in `terraform.tfvars`:

```hcl
enable_vpn          = true
customer_gateway_ip = "<public IP of your router / strongSwan box>"
on_prem_cidrs       = ["192.168.0.0/16"]
enable_hybrid_dns   = true
```

`terraform output vpn_tunnel_outside_ips` gives the two AWS endpoints to configure on the on-prem side. [docs/operations.md](docs/operations.md#testing-the-vpn-with-strongswan) shows how to test with a strongSwan VM.

---

## Verification output

<!-- Add screenshots after you deploy: `make verify` output, the EKS console, the VPC resource map, the VPN tunnel status -->

| | |
|---|---|
| `make verify` | _screenshot_ |
| VPC resource map | _screenshot_ |
| `kubectl get nodes -o wide` | _screenshot_ |

---

## CI

Every push runs:

- `terraform fmt -check` and `terraform validate` (bootstrap + dev)
- **tflint** with the AWS ruleset
- **Checkov** security scan of the Terraform and the Kubernetes manifests (accepted findings are listed in `.checkov.yaml`)
- **kubeconform** schema validation of the manifests

No AWS credentials are needed for CI.

---

## What I'd add for production

- A separate `envs/prod` with `single_nat_gateway = false`, three AZs, `db_deletion_protection = true`
- Transit Gateway instead of peering once there are more than a few VPCs
- AWS Load Balancer Controller + ExternalDNS, Karpenter for node autoscaling
- Interface VPC endpoints (ECR, STS, CloudWatch) to cut NAT traffic further
- Plan/apply from CI using GitHub OIDC → IAM role, with no long-lived keys
