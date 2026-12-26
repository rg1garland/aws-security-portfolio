#!/usr/bin/env bash
# Collect evidence from the running demo into evidence/<date>-app-demo/.
#
#   REGION=us-east-2 TAG=step2-1 bash scripts/collect-evidence.sh
#
# TAG is the image tag that was pushed to ECR. Optional: CLUSTER_NAME, OUT.
#
# For every export this records the command, the UTC time and any error.
# A failed or empty export says CHECK FAILED, so scripts/poam.py will track it.
# It changes nothing in AWS. In the cluster it starts one short-lived test pod.
set -uo pipefail
export MSYS_NO_PATHCONV=1 AWS_PAGER=""   # keep Git Bash from rewriting /aws/... names

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REGION="${REGION:?Set REGION, for example REGION=us-east-2}"
TAG="${TAG:?Set TAG to the image tag that was pushed}"
CLUSTER="${CLUSTER_NAME:-security-portfolio}"
NS=security-portfolio
REPO=aws-security-portfolio
OUT="${OUT:-$ROOT/evidence/$(date +%F)-app-demo}"

# Make sure kubectl points at the demo cluster and nothing else.
context="$(kubectl config current-context 2>/dev/null)"
if [[ "$context" != arn:aws*:eks:"$REGION":*:cluster/"$CLUSTER" ]]; then
  echo "kubectl is not pointing at cluster $CLUSTER in $REGION. Run aws eks update-kubeconfig first." >&2
  exit 1
fi
if [[ -e "$OUT" ]]; then
  echo "$OUT already exists. Evidence is never overwritten: move it or set OUT." >&2
  exit 1
fi
# Needed to check the bucket, and to hide its name in the evidence.
BUCKET="$(sed -nE 's/^[^a-z#]*bucket[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$ROOT/terraform/backend.hcl" 2>/dev/null)"
if [[ -z "$BUCKET" ]]; then
  echo "Cannot read the state bucket name from terraform/backend.hcl." >&2
  exit 1
fi
mkdir -p "$OUT"/{AC_SC,AU,SI_CM}
LOG="$OUT/COLLECTION-LOG.md"
printf '# Collection log\n\nEach line: UTC time, result, file, command.\n\n' > "$LOG"

work="$(mktemp)"
trap 'rm -f "$work"' EXIT
failures=0

# Hide account IDs, AWS key and user IDs, the API endpoint, the state bucket
# name and public IP addresses. Private addresses stay readable.
mask() {
  BUCKET="$BUCKET" perl -pe '
    s/\Q$ENV{BUCKET}\E/<STATE_BUCKET>/g;
    s/(?<![0-9A-Za-z])\d{12}(?![0-9A-Za-z])/<ACCOUNT_ID>/g;
    s/\b(AKIA|ASIA|AIDA|AROA)[A-Z0-9]{12,}\b/<AWS_ID>/g;
    s/\b[0-9A-F]{32}(?=\.[a-z0-9]+\.[a-z0-9-]+\.eks\.amazonaws\.com)/<CLUSTER_ID>/g;
    s/(?<![\d.])(\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3})(?![\d.])/
      my $ip = $1;
      $ip =~ m{^(10\.|127\.|0\.0\.0\.0$|169\.254\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)} ? $ip : "<PUBLIC_IP>"/gex;
  '
}

record() {  # record RESULT FILE COMMAND...
  local result="$1" file="$2"
  shift 2
  printf -- '- %s | %s | %s | `%s`\n' "$started" "$result" "$file" "$(printf '%q ' "$@" | mask)" >> "$LOG"
  echo "  $result  $file"
  [[ "$result" == PASS ]] || failures=$((failures + 1))
}

# save FILE COMMAND...: keep the output. An error or empty output is a failure.
save() {
  local file="$1" code
  shift
  started="$(date -u +%FT%TZ)"
  timeout 90 "$@" > "$OUT/$file" 2> "$work"
  code=$?
  mask < "$OUT/$file" > "$OUT/$file.tmp" && mv "$OUT/$file.tmp" "$OUT/$file"
  if [[ "$code" -ne 0 ]] || ! grep -q '[^[:space:]]' "$OUT/$file"; then
    { echo "CHECK FAILED (exit code $code)"; mask < "$work"; } >> "$OUT/$file"
    record FAIL "$file" "$@"
  else
    record PASS "$file" "$@"
  fi
}

# expect FILE PATTERN COMMAND...: a test. It passes only if the output matches
# PATTERN, so a broken command cannot be mistaken for a blocked action.
expect() {
  local file="$1" pattern="$2" code
  shift 2
  started="$(date -u +%FT%TZ)"
  timeout 90 "$@" > "$work" 2>&1
  code=$?
  { echo "Expected: $pattern"; echo "Exit code: $code"; echo "Output:"; mask < "$work"; } > "$OUT/$file"
  if tr '\r\n' '  ' < "$work" | grep -qE -- "$pattern"; then
    echo "RESULT: PASS" >> "$OUT/$file"
    record PASS "$file" "$@"
  else
    echo "CHECK FAILED: the output does not match" >> "$OUT/$file"
    record FAIL "$file" "$@"
  fi
}

in_app() { echo kubectl -n "$NS" exec deploy/portfolio -- python -c; }
aws_() { echo aws --region "$REGION"; }

echo "Collecting into $OUT"

# --- The app is running -----------------------------------------------------
save SI_CM/app-pods.txt kubectl -n "$NS" get pods -o wide
save SI_CM/app-deployment.json kubectl -n "$NS" get deployment portfolio -o json
save SI_CM/nodes-wide.txt kubectl get nodes -o wide
expect SI_CM/app-health.txt '200 .*"status": ?"ok"' $(in_app) \
  "import urllib.request as u; r=u.urlopen('http://127.0.0.1:8080/health', timeout=5); print(r.status, r.read().decode())"

# --- Least privilege --------------------------------------------------------
expect AC_SC/container-user.txt 'uid=10001 gid=10001' $(in_app) \
  "import os; print(f'uid={os.getuid()} gid={os.getgid()}')"
expect AC_SC/read-only-filesystem.txt 'Read-only file system' $(in_app) \
  "open('/tmp/write-test', 'w')"
# A server-side dry run goes through admission checks but creates nothing.
expect AC_SC/privileged-pod-rejected.txt 'violates PodSecurity.*privileged' \
  kubectl -n "$NS" run privileged-test --image=busybox --restart=Never --privileged --dry-run=server
save AC_SC/auth-can-i.txt kubectl -n "$NS" auth can-i --list "--as=system:serviceaccount:$NS:default"
expect AC_SC/auth-secrets-denied.txt '^no\b' \
  kubectl -n "$NS" auth can-i get secrets "--as=system:serviceaccount:$NS:default"
for role in cluster node vpc-cni flow-logs; do
  save "AC_SC/iam-role-$role.json" $(aws_) iam list-attached-role-policies --role-name "$CLUSTER-$role"
done

# --- Network isolation ------------------------------------------------------
# DNS must work first, so a timeout means blocked and not just a broken network.
egress_test="import socket
address = socket.getaddrinfo('example.com', 443, socket.AF_INET)[0][4]
print('DNS works')
try:
    socket.create_connection(address, 5)
    print('CONNECTED')
except TimeoutError:
    print('BLOCKED by timeout')"
save AC_SC/networkpolicies.txt kubectl -n "$NS" get networkpolicies -o yaml
expect AC_SC/egress-blocked.txt 'DNS works.*BLOCKED by timeout' $(in_app) "$egress_test"
# The same test from a namespace with no policy must connect.
image="$(kubectl -n "$NS" get deployment portfolio -o 'jsonpath={.spec.template.spec.containers[0].image}' 2>/dev/null)"
expect AC_SC/egress-control.txt 'DNS works.*CONNECTED' \
  kubectl -n default run egress-control --rm -i --quiet --restart=Never "--image=$image" --command -- python -c "$egress_test"

# --- Encryption, logging and scanning ---------------------------------------
save AC_SC/eks-cluster.json $(aws_) eks describe-cluster --name "$CLUSTER" --output json --query \
  'cluster.{version:version,publicAccess:resourcesVpcConfig.endpointPublicAccess,allowedCidrs:resourcesVpcConfig.publicAccessCidrs,privateAccess:resourcesVpcConfig.endpointPrivateAccess,logging:logging,encryption:encryptionConfig}'
save AC_SC/state-bucket-encryption.json $(aws_) s3api get-bucket-encryption --bucket "$BUCKET"
save AU/flow-log-config.json $(aws_) ec2 describe-flow-logs --output json --query \
  'FlowLogs[].{Status:FlowLogStatus,Delivery:DeliverLogsStatus,Traffic:TrafficType,LogGroup:LogGroupName}'
save AU/log-retention.json $(aws_) logs describe-log-groups --output json --query \
  "logGroups[?contains(logGroupName,'$CLUSTER')].{name:logGroupName,retentionDays:retentionInDays}"
expect AU/audit-log-sample.txt 'audit\.k8s\.io' $(aws_) logs filter-log-events --max-items 5 \
  --log-group-name "/aws/eks/$CLUSTER/cluster" --log-stream-name-prefix kube-apiserver-audit \
  --output text --query 'events[].message'
expect AU/flow-log-sample.txt '(ACCEPT|REJECT) OK' $(aws_) logs filter-log-events --max-items 20 \
  --log-group-name "/aws/vpc/$CLUSTER/flow-logs" --output text --query 'events[].message'
save SI_CM/ecr-image.json $(aws_) ecr describe-images --repository-name "$REPO" --image-ids "imageTag=$TAG" --output json
expect SI_CM/image-scan.json '"status": "(COMPLETE|ACTIVE)"' $(aws_) ecr describe-image-scan-findings \
  --repository-name "$REPO" --image-id "imageTag=$TAG" --output json

(cd "$OUT" && find . -type f ! -name 'manifest-*' | sed 's|^\./||' | LC_ALL=C sort \
  | while read -r f; do printf '%s  %s\n' "$(sha256sum < "$f" | cut -d' ' -f1)" "$f"; done > manifest-sha256.txt)

echo
echo "$failures failed. Next: python scripts/poam.py ${OUT#"$ROOT"/}"
[[ "$failures" -eq 0 ]]
