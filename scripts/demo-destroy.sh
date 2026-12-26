#!/usr/bin/env bash
# Destroy the demo infrastructure, then list anything that may still be billing.
# Terraform asks for confirmation before it deletes anything.
#
#   bash scripts/demo-destroy.sh                               destroy, then check
#   REGION=us-east-2 bash scripts/demo-destroy.sh --check-only check only (read-only)
#
# Optional variables: REGION, CLUSTER_NAME, PROJECT, KMS_KEY_ID.
set -euo pipefail

TF_DIR="$(cd "$(dirname "$0")/../terraform" && pwd)"
PROJECT="${PROJECT:-aws-security-portfolio}"

check_only=0
case "${1:-}" in
  "") ;;
  --check-only) check_only=1 ;;
  *) echo "Usage: $0 [--check-only]" >&2; exit 2 ;;
esac

for tool in terraform aws; do
  command -v "$tool" >/dev/null || { echo "Missing required tool: $tool" >&2; exit 1; }
done

# Git Bash would rewrite arguments such as /aws/eks/... into Windows paths.
aws_text() { MSYS_NO_PATHCONV=1 aws --region "$REGION" --output text "$@"; }

# Read these before destroying; the outputs disappear with the resources.
# Never guess the region: checking the wrong one would report a false all-clear.
REGION="${REGION:-$(terraform -chdir="$TF_DIR" output -raw region 2>/dev/null || true)}"
if [[ ! "$REGION" =~ ^[a-z]{2}(-[a-z]+)+-[0-9]+$ ]]; then
  echo "Cannot read the region from Terraform. Set it, for example: REGION=us-east-2 bash $0" >&2
  exit 1
fi
CLUSTER="${CLUSTER_NAME:-$(terraform -chdir="$TF_DIR" output -raw cluster_name 2>/dev/null || true)}"
CLUSTER="${CLUSTER:-security-portfolio}"

destroy_failed=0
if [[ "$check_only" -eq 0 ]]; then
  KMS_KEY_ID="${KMS_KEY_ID:-$(aws_text eks describe-cluster --name "$CLUSTER" \
    --query "cluster.encryptionConfig[0].provider.keyArn" 2>/dev/null || true)}"
  # Keep going if destroy fails: that is when the checks matter most.
  terraform -chdir="$TF_DIR" destroy || destroy_failed=1
fi
KMS_KEY_ID="${KMS_KEY_ID:-}"

echo
echo "Checking region $REGION, cluster name $CLUSTER, at $(date -u +%Y-%m-%dT%H:%M:%SZ)"
found=0
failed=0
errors="$(mktemp)"
trap 'rm -f "$errors"' EXIT

# Print only the AWS error code; the full message contains the account ID.
report_failure() {
  local code
  code="$(sed -nE 's/.*An error occurred \(([A-Za-z.]+)\).*/\1/p' "$errors" | head -n 1)"
  echo "  CHECK FAILED  $1 (${code:-unknown error})"
  failed=1
}

check() {
  local label="$1" result
  shift
  if ! result="$(aws_text "$@" 2>"$errors")"; then
    report_failure "$label"
  elif [[ -n "$result" && "$result" != "None" ]]; then
    echo "  FOUND         $label: $result"
    found=1
  else
    echo "  none          $label"
  fi
}

check_ecr() {
  if aws_text ecr describe-repositories --repository-names "$PROJECT" >/dev/null 2>"$errors"; then
    echo "  FOUND         ECR repository: $PROJECT"
    found=1
  elif grep -q RepositoryNotFoundException "$errors"; then
    echo "  none          ECR repository"
  else
    report_failure "ECR repository"
  fi
}

check_kms() {
  local state
  if [[ -z "$KMS_KEY_ID" || "$KMS_KEY_ID" == "None" ]]; then
    echo "  CHECK FAILED  KMS key (key unknown: set KMS_KEY_ID)"
    failed=1
  elif ! state="$(aws_text kms describe-key --key-id "$KMS_KEY_ID" \
      --query "KeyMetadata.KeyState" 2>"$errors")"; then
    report_failure "KMS key"
  elif [[ "$state" == "PendingDeletion" ]]; then
    echo "  scheduled     KMS key: PendingDeletion"
  else
    echo "  FOUND         KMS key: $state"
    found=1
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
# These two are not filtered by tag: anything listed may belong to something else.
check "Network interfaces (all in region)" ec2 describe-network-interfaces \
  --query "NetworkInterfaces[].NetworkInterfaceId"
check "Load balancers (all in region)" elbv2 describe-load-balancers \
  --query "LoadBalancers[].LoadBalancerName"
check "EKS log groups" logs describe-log-groups \
  --log-group-name-prefix "/aws/eks/$CLUSTER/" --query "logGroups[].logGroupName"
check "Flow log groups" logs describe-log-groups \
  --log-group-name-prefix "/aws/vpc/$CLUSTER/" --query "logGroups[].logGroupName"
check_ecr
check_kms

echo
[[ "$destroy_failed" -eq 0 ]] || echo "terraform destroy FAILED. Fix the error and run it again."
[[ "$found" -eq 0 ]] || echo "Resources remain. Review the FOUND items above."
[[ "$failed" -eq 0 ]] || echo "Some checks could not run. Those items are NOT confirmed as removed."
if (( destroy_failed || found || failed )); then
  exit 1
fi
echo "No leftovers found. The state bucket is kept on purpose, and the KMS key"
echo "stays in 'pending deletion' for 7 days."
