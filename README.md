# AWS + Kubernetes Security Portfolio
# Created By Ryan Garland


**U.S. Citizen | Eligible for Secret/Top Secret**

## Objective

Build, harden and document a small cloud workload on AWS and Kubernetes, and map each security control to NIST SP 800-53 Rev. 5 and NIST SP 800-171 Rev. 2 (CMMC Level 2).

## Status

| Stage | Contents | State |
|---|---|---|
| Step 1 | FastAPI landing page, hardened Dockerfile, documentation | Built |
| Step 2 | Terraform and Kubernetes manifests | Coded, not deployed |
| Later | Live EKS demo with evidence, TLS, hash-locked dependencies | Planned |

## Case Study: EKS Demo-and-Destroy & Evidence Archiving (`us-east-2`)

This portfolio project provisions an AWS EKS security baseline in `us-east-2` using Terraform under a demo-and-destroy lifecycle, then archives point-in-time configuration and runtime exports in a SHA-256-verified evidence bundle (`evidence/2026-12-24`, committed in `4ada1541f6b614bc7300f5dfe65d283891a9c813`).

### Key Engineering & Security Decisions
- **Instance Sizing Pivot (`t3.small`):** Pinned the managed `AL2023_x86_64_STANDARD` EKS node group in private subnets to `t3.small` after encountering Free Tier / launch constraints on `t3.medium` (`AsgInstanceLaunchFailures`), preserving reproducible deployment behavior without leaving idle compute running.
- **Least-Privilege IAM & Teardown Blind Spots:** Iterative destruction runs exposed missing IAM actions on `RyanG-Deployer`—including `ec2:DisassociateAddress` and `ec2:DescribeNetworkInterfaces`—highlighting a common IaC lesson: destroy failures can stem from read/enumeration gaps as much as mutate permissions. A final `us-east-2` console pass closes that `403` blind spot across VPC, subnets, NAT Gateway, EIP, ENIs, EKS, ECR, and KMS scheduled deletion (`1ab0b858-5a1f-457d-8547-daf09bfe87b1`).
- **Tamper-Evident Evidence Bundle:** Packaged 10 snapshot files across `AC_SC`, `AU`, and `SI_CM` alongside `manifest-sha256.csv`, verifying hash coverage and scanning exports before committing. Two Kubernetes text exports (`AC_SC/auth-can-i.txt` and `AC_SC/networkpolicies.txt`) recorded `0` bytes at capture time and are documented as collection limitations rather than policy assertions.

### Scope Boundary
This repository represents **architectural and IaC control mapping** aligned to NIST SP 800-171 and CMMC Level 2 concepts for demonstration purposes. It is **not** a C3PAO assessment, official SPRS score, authorization to operate, or formal compliance attestation.


## Architecture

Nothing in the AWS part has been deployed yet. There is no public endpoint: the service is reached with `kubectl port-forward`.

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

| NIST SP 800-53 Rev. 5 | NIST SP 800-171 Rev. 2 (CMMC L2) | Implementation | Status |
|---|---|---|---|
| AC-6 | 3.1.5 | Non-root container (UID 10001) | Implemented |
| CM-2 | 3.4.1 | Versioned Dockerfile, pinned direct dependencies | Implemented |
| CM-7 | 3.4.6 | Slim multi-stage image, API docs disabled | Implemented |
| SI-11 | No direct equivalent | Debug off, no stack traces | Implemented |
| IA-5(7) | No direct equivalent | No embedded credentials | Implemented |
| AC-6 | 3.1.5 | Scoped IAM roles for cluster, nodes, CNI and flow logs | Coded, not deployed |
| SC-28 | 3.13.16 | Encrypted Terraform state and Kubernetes secrets | Coded, not deployed |
| SC-7 | 3.13.1 | Private nodes and default-deny NetworkPolicy | Coded, not deployed |
| SC-8 | 3.13.8 | TLS in transit | Planned |
| AU-2, AU-12 | 3.3.1 | EKS audit logs and VPC flow logs | Coded, not deployed |
| RA-5 | 3.11.2 | Image scanning on push | Coded, not deployed |

This is a personal demonstration project, not a CMMC assessment or certification. The mappings show how each technique supports a control; they do not claim that the control is fully satisfied.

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

Approximate us-east-1 list prices for the default configuration (check current AWS pricing before deploying):

| Resource | Hourly |
|---|---|
| EKS control plane (standard support) | $0.100 |
| 2 x t3.medium worker nodes | $0.083 |
| NAT gateway (plus data processing) | $0.045 |
| Public IPv4 address for NAT | $0.005 |
| 2 x 20 GB gp3 volumes | $0.004 |
| **Total** | **about $0.24** |

That is about $1 for a four-hour demo and about $173 a month if left running. Logs, ECR storage, state storage and the KMS key (about $1 a month) are extra. No load balancer is created. Setting `single_nat_gateway = false` adds a second NAT gateway and address.

### Tear down

```sh
bash scripts/demo-destroy.sh
```

The script runs `terraform destroy`, which asks for confirmation, and then checks for leftover instances, NAT gateways, addresses, volumes, load balancers, VPCs and log groups. It exits with an error if anything remains. To run the teardown by hand: `terraform -chdir=terraform destroy`.

The state bucket is kept for the next demo. To remove it too, empty every object version in the S3 console, then run `terraform destroy` in `terraform/bootstrap`.

