#!/usr/bin/env bash
# Post-deploy checks: confirms the security properties the Terraform is
# supposed to guarantee actually hold in the live account.
#
#   ./scripts/verify.sh [env] [region]

set -uo pipefail

ENV="${1:-dev}"
REGION="${2:-ap-south-1}"
TF="terraform -chdir=envs/${ENV}"

pass=0
fail=0
check() {
  local desc="$1" expected="$2" actual="$3"
  if [[ "$actual" == "$expected" ]]; then
    printf '  \033[32mPASS\033[0m  %s\n' "$desc"
    pass=$((pass + 1))
  else
    printf '  \033[31mFAIL\033[0m  %s (expected %s, got %s)\n' "$desc" "$expected" "$actual"
    fail=$((fail + 1))
  fi
}

for cmd in aws terraform kubectl jq; do
  command -v "$cmd" >/dev/null || { echo "missing: $cmd"; exit 1; }
done

CLUSTER=$($TF output -raw eks_cluster_name)
VPC_ID=$($TF output -raw app_vpc_id)
PEERING_ID=$($TF output -raw peering_connection_id)
DB_ID="$(echo "$CLUSTER" | sed 's/-eks$//')-postgres"

echo "== Network"
check "VPC flow logs active" "ACTIVE" \
  "$(aws ec2 describe-flow-logs --region "$REGION" --filter Name=resource-id,Values="$VPC_ID" \
      --query 'FlowLogs[0].FlowLogStatus' --output text)"

check "default security group has no rules" "0" \
  "$(aws ec2 describe-security-groups --region "$REGION" \
      --filters Name=vpc-id,Values="$VPC_ID" Name=group-name,Values=default \
      --query 'length(SecurityGroups[0].[IpPermissions[], IpPermissionsEgress[]][])' --output text)"

check "database subnets have no internet route" "0" \
  "$(aws ec2 describe-route-tables --region "$REGION" \
      --filters Name=vpc-id,Values="$VPC_ID" Name=tag:Name,Values='*database-rt' \
      --query "length(RouteTables[].Routes[?DestinationCidrBlock=='0.0.0.0/0'][])" --output text)"

check "VPC peering active" "active" \
  "$(aws ec2 describe-vpc-peering-connections --region "$REGION" --vpc-peering-connection-ids "$PEERING_ID" \
      --query 'VpcPeeringConnections[0].Status.Code' --output text)"

echo "== EKS"
check "cluster ACTIVE" "ACTIVE" \
  "$(aws eks describe-cluster --region "$REGION" --name "$CLUSTER" --query 'cluster.status' --output text)"

check "private API endpoint enabled" "True" \
  "$(aws eks describe-cluster --region "$REGION" --name "$CLUSTER" \
      --query 'cluster.resourcesVpcConfig.endpointPrivateAccess' --output text)"

check "public API not open to 0.0.0.0/0" "false" \
  "$(aws eks describe-cluster --region "$REGION" --name "$CLUSTER" --output json \
      | jq '.cluster.resourcesVpcConfig as $c | $c.endpointPublicAccess and ($c.publicAccessCidrs | index("0.0.0.0/0") != null)')"

check "secrets encrypted with KMS" "secrets" \
  "$(aws eks describe-cluster --region "$REGION" --name "$CLUSTER" \
      --query 'cluster.encryptionConfig[0].resources[0]' --output text)"

check "audit logging enabled" "True" \
  "$(aws eks describe-cluster --region "$REGION" --name "$CLUSTER" --output json \
      | jq -r '[.cluster.logging.clusterLogging[] | select(.enabled) | .types[]] | index("audit") != null' \
      | sed 's/true/True/')"

ready=$(kubectl get nodes --no-headers 2>/dev/null | awk '$2=="Ready"' | wc -l | tr -d ' ')
check "at least 2 nodes Ready" "yes" "$([[ $ready -ge 2 ]] && echo yes || echo "$ready")"

check "nodes require IMDSv2" "required" \
  "$(aws ec2 describe-instances --region "$REGION" \
      --filters Name=tag:eks:cluster-name,Values="$CLUSTER" Name=instance-state-name,Values=running \
      --query 'Reservations[0].Instances[0].MetadataOptions.HttpTokens' --output text)"

echo "== RDS"
db=$(aws rds describe-db-instances --region "$REGION" --db-instance-identifier "$DB_ID" --output json)
check "RDS not publicly accessible" "false" "$(jq -r '.DBInstances[0].PubliclyAccessible' <<<"$db")"
check "RDS storage encrypted"       "true"  "$(jq -r '.DBInstances[0].StorageEncrypted' <<<"$db")"
check "RDS password in Secrets Manager" "true" \
  "$(jq -r '.DBInstances[0].MasterUserSecret != null' <<<"$db")"

echo "== DNS / end-to-end"
if kubectl get job -n app db-connectivity-check >/dev/null 2>&1; then
  check "pod reached db.platform.internal:5432" "1" \
    "$(kubectl get job -n app db-connectivity-check -o jsonpath='{.status.succeeded}')"
else
  echo "  SKIP  run 'make deploy-app' first for the end-to-end check"
fi

echo
echo "passed: $pass  failed: $fail"
[[ $fail -eq 0 ]]
