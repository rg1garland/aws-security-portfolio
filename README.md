# AWS + Kubernetes Security Portfolio
Created by Ryan Garland


**U.S. Citizen | Willing to undergo a clearance investigation**

## Objective

Build, harden and document a small cloud workload on AWS and Kubernetes, and map each security control to NIST SP 800-53 Rev. 5 and NIST SP 800-171 Rev. 2 (CMMC Level 2).

## Status

| Stage | Contents | State |
|---|---|---|
| Step 1 | FastAPI landing page, hardened Dockerfile, documentation | Built |
| Step 2 | Terraform: VPC, EKS, ECR, logging | Deployed 2026-12-24 in `us-east-2`, then destroyed |
| Step 2 | Kubernetes manifests for the app | Coded; the evidence does not show the app running in the cluster |
| Later | App deployment with evidence, TLS, hash-locked dependencies | Planned |

## Case Study: EKS Demo-and-Destroy & Evidence Archiving (`us-east-2`)

This portfolio project provisions an AWS EKS security baseline in `us-east-2` using Terraform under a demo-and-destroy lifecycle, then archives point-in-time configuration and runtime exports in an evidence bundle with a SHA-256 manifest (`evidence/2026-12-24`, committed in `4ada1541f6b614bc7300f5dfe65d283891a9c813`). The AWS account ID was later redacted from four of the files; the [redaction record](evidence/2026-12-24/REDACTIONS.md) lists the hashes before and after.

### Key Engineering & Security Decisions
- **Instance Sizing Pivot (`t3.small`):** Moved the managed `AL2023_x86_64_STANDARD` EKS node group in private subnets from `t3.medium` to `t3.small` after launches failed on Free Tier limits (`AsgInstanceLaunchFailures`). The [node group export](evidence/2026-12-24/SI_CM/eks-nodegroup.json) shows the working `t3.small` group. The failure itself is from my notes; I did not save the error output.
- **IAM Teardown Blind Spot (found and fixed):** Destroy runs exposed missing IAM actions on `RyanG-Deployer`, including `ec2:DisassociateAddress` and `ec2:DescribeNetworkInterfaces`. The lesson: a teardown can fail, or can't be verified, because of missing read permissions as well as missing delete permissions.
  - **Before:** the [first check after the teardown](evidence/2026-12-25-teardown/leftover-check.txt) could not list EC2 instances, EBS volumes or load balancers, so it reported them as unconfirmed instead of clean.
  - **Fix:** an administrator added a read-only policy with four `Describe` actions, limited to `us-east-2`. The deployer cannot change its own permissions.
  - **After:** the [second check](evidence/2026-12-25-teardown/leftover-check-after-iam-fix.txt) ran every item and found no leftovers. The [four project IAM roles](evidence/2026-12-25-teardown/named-lookups.txt) are gone and the KMS key is scheduled for deletion.
  - **Still to test:** a full `terraform destroy` with the current permissions, which would confirm the `ec2:DisassociateAddress` fix.
- **Evidence Bundle with a SHA-256 Manifest:** 10 exports with a [manifest](evidence/2026-12-24/manifest-sha256.csv) and an [index](evidence/2026-12-24/INDEX.md) that links each file to a control and states what it does not show. The manifest is unsigned, so it detects accidental changes but does not prove who made the files. Two exports (`AC_SC/auth-can-i.txt` and `AC_SC/networkpolicies.txt`) are empty and are treated as collection failures, not as evidence.

### Scope Boundary
This repository represents **architectural and IaC control mapping** aligned to NIST SP 800-171 and CMMC Level 2 concepts for demonstration purposes. It is **not** a C3PAO assessment, official SPRS score, authorization to operate, or formal compliance attestation.


## Architecture

This is the designed architecture. The infrastructure was deployed for a short demo and destroyed; the app pods are not shown in the evidence. The app has no public endpoint and is reached with `kubectl port-forward`. The EKS API endpoint is public but limited to an IP allowlist.

```mermaid
flowchart LR
    dev[Developer]
    dev -->|docker push| ecr[Amazon ECR<br/>scan on push]
    dev -->|terraform| state[(S3 state<br/>encrypted)]
    dev -->|kubectl, allowed IP only| api[EKS API endpoint]

    subgraph vpc[VPC, 2 availability zones]
        subgraph public[Public subnets]
            nat[NAT gateway]
        end
        subgraph private[Private subnets]
            nodes[Managed nodes] --> pods[App pods<br/>restricted, default-deny]
        end
        nodes --> nat
    end

    api --> nodes
    ecr --> nodes
    api --> cw[CloudWatch Logs]
    vpc --> cw
    kms[KMS key] --> api
```

## Control mapping

**Coded**: in this repository, not shown running. **Partly evidenced**: deployed, and an export supports part of the control. **Planned**: not started.

| NIST SP 800-53 Rev. 5 | NIST SP 800-171 Rev. 2 (CMMC L2) | Implementation | Status | Evidence and gaps |
|---|---|---|---|---|
| AC-6 | 3.1.5 | Non-root container (UID 10001) | Coded | [Dockerfile](Dockerfile) |
| CM-2 | 3.4.1 | Versioned Dockerfile, pinned direct dependencies | Coded | [Dockerfile](Dockerfile), [requirements.txt](app/requirements.txt) |
| CM-7 | 3.4.6 | Slim multi-stage image, API docs disabled | Coded | [Dockerfile](Dockerfile), [main.py](app/main.py) |
| SI-11 | No direct equivalent | Debug off, no stack traces | Coded | [main.py](app/main.py) |
| IA-5(7) | No direct equivalent | No embedded credentials | Coded | Repository contents; no scan report kept |
| AC-6 | 3.1.5 | Scoped IAM roles for cluster, nodes, CNI and flow logs | Partly evidenced | [Flow log role in use](evidence/2026-12-24/AU/vpc-flow-logs.json). Role policies not exported. |
| SC-28 | 3.13.16 | Encrypted Terraform state and Kubernetes secrets | Partly evidenced | [KMS encryption of secrets](evidence/2026-12-24/AC_SC/eks-cluster.json). State encryption not exported. |
| SC-7 | 3.13.1 | Private nodes and default-deny NetworkPolicy | Partly evidenced | [Nodes have no external IP](evidence/2026-12-24/SI_CM/nodes-wide.txt). NetworkPolicy [export is empty](evidence/2026-12-24/AC_SC/networkpolicies.txt). |
| SC-8 | 3.13.8 | TLS in transit | Planned | None |
| AU-2, AU-12 | 3.3.1 | EKS audit logs and VPC flow logs | Partly evidenced | [Audit logging on](evidence/2026-12-24/AC_SC/eks-cluster.json), [flow log active](evidence/2026-12-24/AU/vpc-flow-logs.json). No log records exported. |
| RA-5 | 3.11.2 | Image scanning on push | Partly evidenced | [Scan-on-push enabled](evidence/2026-12-24/SI_CM/ecr-repo.json). No scan results. |

This is a personal demonstration project, not a CMMC assessment or certification. The mappings show how each technique supports a control; they do not claim that the control is fully satisfied.

## Tracking the gaps (POA&M)

Empty, failed or missing evidence opens an entry in a [plan of action and milestones](poam/poam.csv). A [short Python script](scripts/poam.py) adds the entries; a person closes them with a link to proof. Two entries are open (the empty exports) and one is closed (the teardown check that lacked permissions). See [how it works](poam/README.md).

## Security decisions

- **Private worker nodes.** The public API endpoint only accepts the addresses you list.
- **Limited node credentials.** IMDSv2 with a hop limit of 1, and the CNI permissions sit on its own Pod Identity role.
- **AWS managed policies.** The cluster, node and CNI roles use them, and they contain wildcard resources. Replacing them is a possible hardening step.
- **No secrets in the repository or image.** `.dockerignore` denies everything except the two files the build needs.
- **Small attack surface.** No JavaScript, no external assets, and the interactive API documentation is disabled.
- **Browser hardening.** A restrictive Content-Security-Policy (the stylesheet is allowed by hash), plus `nosniff`, frame denial and no referrer. The `Server` header is suppressed.
- **Pinned inputs.** The base image is pinned by digest and the direct Python dependencies by version.
- **Known gap.** Transitive Python packages are not yet locked by hash.

## Run locally

With Python 3.12 or later:

```sh
python -m venv venv
# Windows: venv\Scripts\activate    macOS/Linux: source venv/bin/activate
pip install -r app/requirements.txt
uvicorn main:app --app-dir app --host 127.0.0.1 --port 8080 --no-server-header
```

Then open <http://127.0.0.1:8080>. The health endpoint is `/health`.

With Docker, including a read-only root filesystem, resource limits and dropped capabilities:

```sh
docker build -t security-portfolio:step1 .
docker run --rm -p 127.0.0.1:8080:8080 \
  --read-only --cap-drop ALL --security-opt no-new-privileges \
  --cpus 0.5 --memory 256m \
  security-portfolio:step1
```

## Deploy the AWS demo

**These steps create billable resources.** Read the cost section and have time to tear down before starting.

Prerequisites: Terraform 1.17, AWS CLI v2, `kubectl`, Docker, and a non-root AWS identity (preferably temporary credentials) that may create these resources. The commands are for a POSIX shell (Git Bash on Windows).

### 1. Create the state bucket (once)

```sh
cd terraform/bootstrap
terraform init
terraform apply -var="state_bucket_name=<globally-unique-name>"
cd ..
```

### 2. Create the infrastructure

```sh
cp backend.hcl.example backend.hcl                 # set the bucket name
cp terraform.tfvars.example terraform.tfvars       # set your public IP as a /32
terraform init -backend-config=backend.hcl
terraform fmt -check && terraform validate
terraform plan -out=tfplan
terraform apply tfplan
```

Teardown for this step and everything after it: `terraform destroy` (see below).

### 3. Push the image

```sh
REGION=$(terraform output -raw region)
REPO=$(terraform output -raw ecr_repository_url)
cd ..
TAG=step2-1   # tags are immutable, so use a new one for each push

aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "${REPO%%/*}"
docker build --platform linux/amd64 --provenance=false -t "$REPO:$TAG" .
docker push "$REPO:$TAG"

DIGEST=$(aws ecr describe-images --region "$REGION" --repository-name "${REPO#*/}" \
  --image-ids imageTag="$TAG" --query 'imageDetails[0].imageDigest' --output text)
```

### 4. Deploy to Kubernetes

```sh
aws eks update-kubeconfig --region "$REGION" --name "$(terraform -chdir=terraform output -raw cluster_name)"
kubectl apply -f k8s/namespace.yaml
kubectl apply -f k8s/networkpolicy.yaml -f k8s/service.yaml
sed "s|IMAGE_PLACEHOLDER|$REPO@$DIGEST|" k8s/deployment.yaml | kubectl apply -f -
kubectl -n security-portfolio rollout status deployment/portfolio
```

Teardown: `terraform destroy` removes the cluster and these objects with it.

### 5. Verify

```sh
kubectl get nodes
kubectl -n security-portfolio get pods
kubectl -n security-portfolio port-forward svc/portfolio 8080:80   # open http://127.0.0.1:8080

# Egress must be blocked: this command should fail with a timeout.
kubectl -n security-portfolio exec deploy/portfolio -- \
  python -c "import urllib.request; urllib.request.urlopen('https://example.com', timeout=5)"

# Scan results for the pushed image
aws ecr describe-image-scan-findings --region "$REGION" \
  --repository-name aws-security-portfolio --image-id imageTag="$TAG"
```

Control plane and flow logs are in CloudWatch under `/aws/eks/` and `/aws/vpc/`.

## Cost control: demo and destroy

Approximate us-east-1 list prices for two `t3.small` nodes (check current AWS pricing before deploying):

| Resource | Hourly |
|---|---|
| EKS control plane (standard support) | $0.100 |
| 2 x t3.small worker nodes | $0.042 |
| NAT gateway (plus data processing) | $0.045 |
| Public IPv4 address for NAT | $0.005 |
| 2 x 20 GB gp3 volumes | $0.004 |
| **Total** | **about $0.20** |

That is about $0.80 for a four-hour demo and about $143 a month if left running. Logs, ECR storage, state storage and the KMS key (about $1 a month) are extra. No load balancer is created. Setting `single_nat_gateway = false` adds a second NAT gateway and address.

### Tear down

```sh
bash scripts/demo-destroy.sh
```

The script runs `terraform destroy`, which asks for confirmation, and then checks for leftover instances, NAT gateways, addresses, volumes, network interfaces, load balancers, VPCs, log groups, the ECR repository and the KMS key. It exits with an error if anything remains or if a check could not run. To run the teardown by hand: `terraform -chdir=terraform destroy`.

To repeat only the checks, which are read-only (set `KMS_KEY_ID` too if you want the key checked):

```sh
REGION=us-east-2 bash scripts/demo-destroy.sh --check-only
```

The state bucket is kept for the next demo. To remove it too, empty every object version in the S3 console, then run `terraform destroy` in `terraform/bootstrap`.

