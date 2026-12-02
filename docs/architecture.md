# Architecture & design decisions

## Address plan

| Network | CIDR | Notes |
|---|---|---|
| App VPC | `10.10.0.0/16` | EKS + RDS |
| ├ public (per AZ) | `10.10.0.0/24`, `10.10.1.0/24`, (`10.10.2.0/24`) | ALB, NAT only. Instances don't get public IPs (`map_public_ip_on_launch = false`) |
| ├ private (per AZ) | `10.10.16.0/20`, `10.10.32.0/20`, (`10.10.48.0/20`) | Nodes **and pods**. The VPC CNI gives every pod a VPC IP, so these are sized at 4,091 usable IPs each |
| └ database (per AZ) | `10.10.200.0/24`, `10.10.201.0/24`, (`10.10.202.0/24`) | RDS only |
| Shared-services VPC | `10.20.0.0/16` | Private subnets only |
| On-prem (example) | `192.168.0.0/16` | Reached over the VPN |

All subnet CIDRs come from `cidrsubnet()` in `modules/network/main.tf`, so changing the VPC CIDR re-derives the whole plan. None of the ranges overlap, which peering and VPN both require.

## Why three tiers

- **Public** holds only things that must face the internet: the NAT gateways and, later, internet-facing load balancers. Nothing that stores data lives here.
- **Private** holds compute. Outbound internet goes through NAT for image pulls and AWS APIs. Inbound only arrives through a load balancer or from trusted networks.
- **Database** has its own route table with **no `0.0.0.0/0` route**. Even if a security group were misconfigured, the database couldn't talk to the internet. Peering and VPN routes are added here explicitly so the shared VPC and on-prem can reach PostgreSQL.

## Route tables

| Route table | Routes |
|---|---|
| public | local, `0.0.0.0/0 → IGW` |
| private-*az* (one per AZ) | local, `0.0.0.0/0 → NAT in same AZ`, `10.20.0.0/16 → peering`, on-prem → VGW (propagated) |
| database | local, `10.20.0.0/16 → peering`, on-prem → VGW (propagated) |
| shared private | local, `10.10.0.0/16 → peering` |

The public route table never learns the peer or on-prem CIDRs, so a compromised host in the public tier can't reach them.

**One private route table per AZ.** With `single_nat_gateway = false`, each AZ egresses through its own NAT, so losing an AZ doesn't take down egress for the others. Dev uses one NAT to save money, and switching is a single variable change.

## Security groups vs. NACLs

The two layers do different jobs:

- **Security groups** (stateful) carry the precise rules. The RDS SG allows 5432 from the **EKS cluster security group ID** rather than a CIDR, so new nodes are covered automatically and nothing else in the subnet is.
- **NACLs** (stateless) are a coarse backstop at the subnet boundary: the database tier accepts 5432 only from the private subnets and listed trusted CIDRs, and the implicit deny drops everything else. Because NACLs are stateless, return traffic on ephemeral ports (1024–65535) is allowed explicitly.

The VPC's **default security group is emptied** (`aws_default_security_group` with no rules), so nothing can rely on it by accident.

## EKS

| Decision | Reason |
|---|---|
| Nodes and control-plane ENIs in private subnets | Nodes have no public IPs and no inbound path from the internet |
| Private API endpoint always on; public endpoint only when `eks_api_allowed_cidrs` is set | kubectl from your IP works, and leaving the list empty makes the API private-only. A validation rule rejects `0.0.0.0/0` |
| `authentication_mode = "API"` (access entries) | Replaces the `aws-auth` ConfigMap, so access is managed in Terraform/IAM and can't be broken by a bad ConfigMap edit |
| KMS envelope encryption for Secrets | etcd Secrets are encrypted with a customer-managed key that has rotation on |
| All five control-plane log types → CloudWatch (30-day retention) | `audit` especially: who did what to the cluster |
| IRSA (OIDC provider) | Pods get scoped IAM roles. The VPC CNI uses its own IRSA role, so `AmazonEKS_CNI_Policy` is **not** on the node role |
| Launch template: IMDSv2 required, hop limit 1, encrypted gp3 root volume | Pods can't reach the node's instance-profile credentials through IMDS |
| SSM Session Manager instead of SSH | No key pairs and no port 22 |
| VPC CNI with `enableNetworkPolicy` | Kubernetes NetworkPolicies are enforced natively, without installing Calico |
| Managed node group, `max_unavailable = 1`, `desired_size` ignored after create | Rolling AMI updates with drain, and an autoscaler can own the size |

## RDS for PostgreSQL

| Decision | Reason |
|---|---|
| Isolated database subnets, `publicly_accessible = false` | No public IP, no internet route |
| Multi-AZ | Synchronous standby in a second AZ with automatic failover (turn off in dev to halve the cost) |
| `manage_master_user_password = true` | RDS generates the password and keeps it in Secrets Manager. It never appears in tfvars or Terraform state |
| Customer-managed KMS key | Storage, snapshots, Performance Insights and the master secret are all encrypted with a key we control |
| Parameter group: `rds.force_ssl = 1`, connection and slow-query logging | Plaintext connections are rejected, and logins and slow queries are logged to CloudWatch |
| IAM database authentication enabled | Apps can use short-lived IAM tokens (through IRSA) instead of static passwords |
| Storage autoscaling 20 → 100 GiB, 7-day backups, final snapshot | Room to grow, point-in-time restore, and a safety net on destroy |

## VPC peering

The shared-services VPC stands in for things like monitoring, CI runners or a jump host. It has **no IGW and no NAT**: its only path anywhere is the peering connection.

- `allow_remote_vpc_dns_resolution` is on for both sides, so `*.rds.amazonaws.com` resolves to the **private** IP from the peer.
- Peering is **non-transitive**: the shared VPC can't use the app VPC's VPN to reach on-prem. That's deliberate segmentation.
- Both VPCs share the `platform.internal` private zone, so `db.platform.internal` works the same everywhere.

## Site-to-Site VPN

- A **Virtual Private Gateway** on the AWS side and a **Customer Gateway** for the on-prem device, giving **two tunnels** that terminate in different AZs for redundancy.
- Tunnel crypto is restricted to **IKEv2, AES-256 / AES-256-GCM, SHA-2, and DH groups 14/19/20/21**. Older options (IKEv1, SHA-1, DH 2) are not offered.
- Static routing by default (`static_routes_only = true`), with BGP available as a variable. On-prem routes **propagate** into the private and database route tables, so no static routes need maintaining on the AWS side.
- Tunnel logs go to CloudWatch, and a `TunnelState < 1` alarm fires when either tunnel drops.

## Route 53

- **Private hosted zone** `platform.internal`, associated with both VPCs. Apps connect to `db.platform.internal` (a CNAME to the RDS endpoint), so moving or restoring the database only changes one record.
- **Hybrid DNS** (optional, needs the VPN):
  - The *inbound* Resolver endpoint lets on-prem DNS servers conditionally forward `platform.internal` into AWS.
  - The *outbound* endpoint plus a forwarding rule sends `corp.example.local` queries from AWS to on-prem DNS.
  - Endpoint ENIs sit in two private subnets (two AZs) behind a security group that allows only TCP/UDP 53 from on-prem.

## Observability

| Signal | Destination |
|---|---|
| VPC Flow Logs (ALL, 60 s aggregation) | CloudWatch `/vpc/<name>/flow-logs` |
| EKS control plane (api, audit, authenticator, controllerManager, scheduler) | CloudWatch `/aws/eks/<cluster>/cluster` |
| RDS postgresql + upgrade logs, Enhanced Monitoring, Performance Insights | CloudWatch / RDS console |
| VPN tunnel logs + tunnel-down alarm | CloudWatch `/vpn/<name>/tunnels` |
