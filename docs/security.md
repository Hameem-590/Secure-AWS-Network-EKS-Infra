# Security controls

What each control protects against, and where it lives in the code.

| Threat | Control | Code |
|---|---|---|
| Database reachable from the internet | Isolated DB subnets with no default route; `publicly_accessible = false`; NACL allows only 5432 from app subnets | `modules/network`, `modules/rds-postgres` |
| Lateral movement inside the VPC | SG-to-SG rule (only the EKS cluster SG reaches RDS); empty default SG; NetworkPolicy default-deny in the app namespace | `modules/rds-postgres`, `modules/network`, `k8s/network-policies.yaml` |
| Public tier compromised → pivot to peer / on-prem | Peer and on-prem routes exist only in private and database route tables | `envs/dev/main.tf` |
| Kubernetes API brute force / exposure | Private endpoint always on; public endpoint optional and restricted to listed CIDRs (0.0.0.0/0 rejected) | `modules/eks/variables.tf` |
| Pod steals node IAM credentials | IMDSv2 required, hop limit 1; CNI permissions moved off the node role into IRSA | `modules/eks/node_group.tf`, `modules/eks/iam.tf` |
| Secrets readable from etcd backups | KMS envelope encryption of Kubernetes Secrets, key rotation on | `modules/eks/main.tf` |
| DB password leaked through tfvars, state or git | RDS-managed master password in Secrets Manager; `*.tfvars` git-ignored | `modules/rds-postgres/main.tf`, `.gitignore` |
| Data at rest exposed | CMK encryption on RDS storage, snapshots, PI and secrets; encrypted EBS on nodes; KMS on the state bucket | multiple |
| Data in transit sniffed | `rds.force_ssl = 1`; IPsec with AES-256/SHA-2 for on-prem; TLS-only bucket policy on state | `modules/rds-postgres`, `modules/site-to-site-vpn`, `bootstrap` |
| Weak VPN crypto negotiated | Tunnels limited to IKEv2, AES-256(-GCM), SHA-2, DH 14/19/20/21 | `modules/site-to-site-vpn/main.tf` |
| Privileged containers | Pod Security Admission `restricted` on the namespace; non-root, read-only root FS, all capabilities dropped | `k8s/` |
| SSH key sprawl | No key pairs; node access through SSM Session Manager | `modules/eks/iam.tf` |
| "Who changed what?" | EKS audit logs, VPC Flow Logs, VPN tunnel logs, versioned state bucket | multiple |
| Insecure IaC merged | Checkov + tflint in CI on every push | `.github/workflows/ci.yml` |

## Accepted findings

These Checkov findings are skipped in `.checkov.yaml` on purpose:

| Check | Why it's accepted here |
|---|---|
| `CKV_AWS_39`, `CKV_AWS_38`: EKS public endpoint | Enabled only when `eks_api_allowed_cidrs` is set, and restricted to those CIDRs. Set it to `[]` for a private-only API (then use a bastion or the VPN for kubectl) |
| `CKV2_AWS_64`: KMS key policy | The default key policy (account root plus IAM) is used. A dedicated key policy is a production follow-up |
| `CKV_AWS_158`: log group CMK | Log groups use CloudWatch's default encryption. A CMK per log group adds cost without much benefit in a lab |
| `CKV_AWS_144`, `CKV_AWS_18`, `CKV2_AWS_62`: state bucket replication / access logs / events | One state bucket per lab account. Versioning gives rollback |
| `CKV_K8S_43`: image digests | Sample images are pinned by tag for readability |

## Known limitations

- Node hop limit 1 means add-ons that need IMDS (for example the AWS Load Balancer Controller) must be given `region` and `vpcId` explicitly or use IRSA. This is intended.
- The shared VPC has no NAT. Anything deployed there needs VPC interface endpoints (SSM, ECR) or goes through peering.
