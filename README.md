# AWS + Kubernetes Security Portfolio
Created by Ryan Garland

**U.S. Citizen | Willing to undergo a clearance investigation**

I deployed an AWS network and Kubernetes cluster with Terraform and mapped the design to NIST SP 800-171 Rev. 2 (CMMC Level 2). I then collected evidence, tracked the gaps in an action plan, and removed everything to control cost.

## What this project shows

| What I did | Proof |
|---|---|
| Deployed an AWS network and Kubernetes cluster with Terraform | [Terraform code](terraform/), and exports of the [cluster](evidence/2026-12-24/AC_SC/eks-cluster.json), [nodes](evidence/2026-12-24/SI_CM/nodes-wide.txt) and [network logging](evidence/2026-12-24/AU/vpc-flow-logs.json) from 2026-12-24 |
| Mapped the design to NIST SP 800-171 and 800-53 | [Control mapping](#control-mapping), with the evidence and gaps for each control |
| Collected evidence | [Evidence index](evidence/2026-12-24/INDEX.md): what each file shows, and what it does not |
| Tracked gaps in an action plan | [POA&M](poam/poam.csv): two open, one closed with proof. See [how it works](poam/README.md) |
| Removed everything and checked | [Final check](evidence/2026-12-25-teardown/leftover-check-after-iam-fix.txt): nothing left running |

## What I discovered

- **A matching hash does not mean good evidence.** Two exports were empty, and their hashes still matched. Both are now open POA&M entries.
- **The deploy account could not prove its own cleanup.** It lacked read access to three resource types. I had the check report them as unconfirmed, added four read-only permissions as an administrator, and ran it again to prove nothing was left.
- **A safety check could give a false all clear.** The teardown script could check the wrong region. It now stops instead of guessing.
- **My documentation contradicted my evidence.** I compared every claim with the files and corrected the ones I could not prove.
- **Evidence can leak details.** Four files contained the AWS account ID. I redacted them and recorded the hashes before and after.

[Read the full findings](docs/FINDINGS.md): what happened, how it was found, the fix, the proof and the lesson for each.

## How it works

```mermaid
flowchart LR
    deploy[Deploy<br/>Terraform] --> collect[Collect evidence<br/>exports and hashes]
    collect --> check{"Empty, failed<br/>or missing?"}
    check -->|No| map[Link to a<br/>NIST control]
    check -->|Yes| poam["Open a<br/>POA&M entry"]
    poam --> fix[Fix and<br/>collect again]
    fix --> close[A person closes it<br/>with proof]
    map --> destroy[Destroy and<br/>check for leftovers]
    close --> destroy
```

| Part | What it does |
|---|---|
| [terraform/](terraform/) | Builds the network, cluster, encryption key, logging and image registry |
| [k8s/](k8s/) | Runs the app as a non-root user with network traffic denied by default (written, not yet shown running) |
| [app/](app/) and [Dockerfile](Dockerfile) | A small web page in a locked-down container |
| [scripts/](scripts/) | Collects evidence, opens POA&M entries, and destroys and checks the demo |
| [evidence/](evidence/) | Exports from the live environment, with hashes |
| [poam/](poam/) | The action plan for open gaps |

### Architecture

This is the full design. The network, cluster and nodes were deployed; the evidence does not show the app pods running. The app has no public endpoint and is reached with `kubectl port-forward`. The EKS API endpoint is public but limited to an IP allowlist.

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

## What is not done yet

- **The app has not been shown running in the cluster.** The [pod list](evidence/2026-12-24/SI_CM/pods-all.txt) has only system pods. The next demo will deploy it and close the two open POA&M entries.
- **No TLS in transit** for the app (SC-8).
- **Python packages are only partly locked.** Direct dependencies are pinned by version; indirect ones are not locked by hash.
- **A full `terraform destroy` with the current permissions** still needs a test.

## Roadmap

Planned work, in order. None of it is done yet.

| Goal | What it will show |
|---|---|
| 1. Run the app on the cluster and collect evidence | Network blocking, non-root containers and image scanning working in practice. Aims to close POAM-001 and POAM-002 (target 2027-01-31) and test a full `terraform destroy`. |
| 2. Write one control as a System Security Plan (SSP) entry, with a boundary diagram | SC-7 / 3.13.1 from start to finish: the requirement, how it is met, how it was tested, the evidence and what is left |
| 3. Trace account activity with AWS CloudTrail | Who did what, and when, during a deployment |
| 4. Try automated compliance checks with AWS Config and Security Hub | How automated results compare with my manual control mapping |

## Security decisions

- **Private worker nodes.** The public API endpoint only accepts the addresses you list.
- **Limited node credentials.** IMDSv2 with a hop limit of 1, and the CNI permissions sit on its own Pod Identity role.
- **AWS managed policies.** The cluster, node and CNI roles use them, and they contain wildcard resources. Replacing them is a possible hardening step.
- **No secrets in the repository or image.** `.dockerignore` denies everything except the two files the build needs.
- **Small attack surface.** No JavaScript, no external assets, and the interactive API documentation is disabled.
- **Browser hardening.** A restrictive Content-Security-Policy (the stylesheet is allowed by hash), plus `nosniff`, frame denial and no referrer. The `Server` header is suppressed.
- **Pinned inputs.** The base image is pinned by digest and the direct Python dependencies by version.

## Run it yourself

See [Run, deploy and tear down](docs/DEPLOY.md). Running it locally is free. The AWS demo costs about $0.20 an hour and is destroyed after each use.

## Scope boundary

This is a personal project that maps a design to NIST SP 800-171 and CMMC Level 2 concepts. It is **not** a C3PAO assessment, official SPRS score, authorization to operate, or formal compliance attestation.

**AI tools I used:** Gemini walked me through the IAM controls and the deployment. Claude Code helped me audit the repository, and wrote and tested the evidence and POA&M scripts and much of the documentation. I ran the deployment and the AWS console steps, and approved the changes.
