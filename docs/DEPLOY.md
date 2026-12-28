# Run, deploy and tear down

Run all commands from the repository root unless a step changes folder. Back to the [README](../README.md).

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

**Set your region.** The example files default to `us-east-1`; the 2026-12-24 demo used `us-east-2`. Set the same region in `backend.hcl` and `terraform.tfvars`, and add `-var="region=<region>"` to the bootstrap command.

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

### 6. Collect evidence

```sh
REGION="$REGION" TAG="$TAG" bash scripts/collect-evidence.sh
python scripts/poam.py "evidence/$(date +%F)-app-demo"
```

The first script saves each export with its command, time and any error, and hides account details. The second opens a POA&M entry for anything empty or failed. The collection script has been tested with stand-in commands only; it has not yet run against a real cluster.

When finished, tear everything down: `bash scripts/demo-destroy.sh`.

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
