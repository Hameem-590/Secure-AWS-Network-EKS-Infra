# Operations

## Deploy order

Terraform resolves dependencies itself, but this is what happens during `make apply`:

1. Both VPCs, subnets, IGW, NAT, route tables, NACLs, flow logs (~2 min)
2. VPC peering + routes (seconds)
3. EKS control plane (~10 min) → VPC CNI + kube-proxy add-ons → managed node group (~3 min) → CoreDNS
4. RDS PostgreSQL (~10–15 min for Multi-AZ; runs in parallel with EKS)
5. Route 53 private zone + `db` record
6. VPN + Resolver endpoints (only if enabled)

## Day-2 tasks

**Get the database password** (it is never in Terraform state):

```bash
aws secretsmanager get-secret-value \
  --secret-id "$(terraform -chdir=envs/dev output -raw rds_master_secret_arn)" \
  --query SecretString --output text | jq -r .password
```

**Shell into a node** (no SSH):

```bash
aws ssm start-session --target <instance-id>
```

**Upgrade Kubernetes:** bump `kubernetes_version` by one minor version and apply. The control plane goes first, and the managed node group then rolls one node at a time (`max_unavailable = 1`).

**Scale nodes:** change `node_max_size`. `desired_size` is ignored after creation so that an autoscaler can own it.

**Rotate to per-AZ NAT for HA:** set `single_nat_gateway = false` and apply. Each private route table switches to its own AZ's NAT.

## Testing the VPN with strongSwan

If you don't have a physical router, an EC2 instance in another region or a home-lab VM running strongSwan works as the "on-prem" side.

1. Set `enable_vpn = true` and `customer_gateway_ip` to that machine's public IP, then apply.
2. In the console, open **VPC → Site-to-Site VPN → Download configuration** and choose *Strongswan*. The pre-shared keys are in that file. They're deliberately not exposed as Terraform outputs.
3. Configure IKEv2 with AES-256 / SHA-256 / DH 14 to match the tunnel policy.
4. Tunnel status turns **UP** in the console, and the `*-vpn-tunnel-down` alarm goes back to OK.
5. From on-prem: `pg_isready -h <rds-private-ip> -p 5432`. With hybrid DNS on, point a conditional forwarder for `platform.internal` at the `dns_inbound_resolver_ips` output and use `db.platform.internal`.

## Troubleshooting

| Symptom | Check |
|---|---|
| `kubectl` times out | Is your current IP in `eks_api_allowed_cidrs`? (`curl -s https://checkip.amazonaws.com`) |
| Nodes stuck `NotReady` | `aws eks describe-addon --cluster-name <c> --addon-name vpc-cni`; private route table has a NAT route |
| `db-connectivity-check` job fails at DNS | CoreDNS pods running? Is the private zone associated with the app VPC? |
| Job fails at `pg_isready` | Flow logs for `REJECT` records on the DB subnet ENIs show which layer dropped it (NACL vs. SG). Does the pod have the `db-client: "true"` label? |
| Peer VPC can't reach RDS | `describe-vpc-peering-connections` status is `active`; DB route table has the `10.20.0.0/16` route; DB NACL lists the shared CIDR |
| VPN tunnel DOWN | Tunnel logs in `/vpn/<name>/tunnels`. Usually a mismatched IKE proposal or a missing UDP 500/4500 allowance on the on-prem firewall |

## Cost

Approximate on-demand prices in ap-south-1. Check current AWS pricing before relying on these.

| Resource | Approx. hourly |
|---|---|
| EKS control plane | $0.10 |
| 2 × t3.medium nodes | ~$0.09 |
| NAT gateway (single) + data | ~$0.06 + per-GB |
| RDS db.t4g.micro (single-AZ / Multi-AZ) | ~$0.02 / ~$0.04 |
| Site-to-Site VPN (if enabled) | ~$0.05 |
| Route 53 Resolver endpoints (if enabled, 4 ENIs) | ~$0.50 |

That's roughly **$0.25–0.30/hour** for the default lab setup without the VPN or Resolver. Destroy it when you're done:

```bash
make destroy
```

`make destroy` deletes the Kubernetes workloads first, so that no load balancers or ENIs are left holding the VPC.
