#!/usr/bin/env bash
# Destroy the demo infrastructure, then list anything that may still be billing.
# Terraform asks for confirmation before it deletes anything.
set -euo pipefail

TF_DIR="$(cd "$(dirname "$0")/../terraform" && pwd)"
PROJECT="${PROJECT:-aws-security-portfolio}"

for tool in terraform aws; do
  command -v "$tool" >/dev/null || { echo "Missing required tool: $tool" >&2; exit 1; }
done

# Read these before destroying; the outputs disappear with the resources.
REGION="${REGION:-$(terraform -chdir="$TF_DIR" output -raw region 2>/dev/null || echo us-east-1)}"
CLUSTER="${CLUSTER_NAME:-$(terraform -chdir="$TF_DIR" output -raw cluster_name 2>/dev/null || echo security-portfolio)}"

terraform -chdir="$TF_DIR" destroy

echo
echo "Checking region $REGION for leftovers..."
leftovers=0

check() {
  local label="$1" result
  shift
  if ! result="$(aws --region "$REGION" --output text "$@")"; then
    echo "  CHECK FAILED  $label"
    leftovers=1
  elif [[ -n "$result" && "$result" != "None" ]]; then
    echo "  FOUND         $label: $result"
    leftovers=1
  else
    echo "  none          $label"
  fi
}

tag="Name=tag:Project,Values=$PROJECT"

check "EKS cluster" eks list-clusters \
  --query "clusters[?@=='$CLUSTER']"
check "EC2 instances" ec2 describe-instances \
  --filters "$tag" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query "Reservations[].Instances[].InstanceId"
check "NAT gateways" ec2 describe-nat-gateways \
  --filter "$tag" "Name=state,Values=pending,available,deleting" \
  --query "NatGateways[].NatGatewayId"
check "Elastic IPs" ec2 describe-addresses \
  --filters "$tag" --query "Addresses[].AllocationId"
check "EBS volumes" ec2 describe-volumes \
  --filters "$tag" --query "Volumes[].VolumeId"
check "VPCs" ec2 describe-vpcs \
  --filters "$tag" --query "Vpcs[].VpcId"
# Not filtered by tag: review anything listed, it may belong to something else.
check "Load balancers (all in region)" elbv2 describe-load-balancers \
  --query "LoadBalancers[].LoadBalancerName"
check "EKS log groups" logs describe-log-groups \
  --log-group-name-prefix "/aws/eks/$CLUSTER/" --query "logGroups[].logGroupName"
check "Flow log groups" logs describe-log-groups \
  --log-group-name-prefix "/aws/vpc/$CLUSTER/" --query "logGroups[].logGroupName"

echo
if [[ "$leftovers" -ne 0 ]]; then
  echo "Review the items above in the AWS console." >&2
  exit 1
fi
echo "No leftovers found. The state bucket is kept on purpose, and the KMS key"
echo "stays in 'pending deletion' for 7 days."
