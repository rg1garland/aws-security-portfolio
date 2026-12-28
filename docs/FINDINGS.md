# What I discovered

Problems found while building, deploying and auditing this project, and what each one taught me. Open items are tracked in the [POA&M](../poam/poam.csv).

| # | Discovery | Status |
|---|---|---|
| 1 | [Two evidence files were empty](#1-two-evidence-files-were-empty) | Open: POAM-001, POAM-002 |
| 2 | [The deploy account could not verify its own teardown](#2-the-deploy-account-could-not-verify-its-own-teardown) | Fixed: POAM-003 |
| 3 | [The teardown script could check the wrong region](#3-the-teardown-script-could-check-the-wrong-region) | Fixed |
| 4 | [The README contradicted the evidence](#4-the-readme-contradicted-the-evidence) | Fixed |
| 5 | [The evidence contained the AWS account ID](#5-the-evidence-contained-the-aws-account-id) | Redacted |
| 6 | [The first node size would not launch](#6-the-first-node-size-would-not-launch) | Fixed |
| 7 | [A hidden character broke the evidence script](#7-a-hidden-character-broke-the-evidence-script) | Fixed |

## 1. Two evidence files were empty

- **What happened:** the exports for Kubernetes permissions and network policies were saved as 0-byte files. Their hashes matched the manifest, so the bundle looked complete.
- **How it was found:** checking file sizes and contents, not only hashes.
- **Likely cause:** the commands wrote their messages to the error output, which was not saved. The [evidence index](../evidence/2026-12-24/INDEX.md#collection-limits) explains the reasoning. The exact commands were not recorded, so this is not certain.
- **Fix so far:** a [script](../scripts/poam.py) now opens a POA&M entry for any empty, failed or missing evidence. A new [collection script](../scripts/collect-evidence.sh) records the command, time and error for each export. Both entries stay open until new exports exist.
- **Lesson:** a matching hash proves a file has not changed. It does not prove the file contains anything.

## 2. The deploy account could not verify its own teardown

- **What happened:** after the demo was destroyed, the deploy account was not allowed to list EC2 instances, EBS volumes or load balancers. Earlier destroy runs had also failed on missing permissions, including `ec2:DisassociateAddress` and `ec2:DescribeNetworkInterfaces`.
- **How it was found:** a read-only check for leftovers, which reported [three items it could not confirm](../evidence/2026-12-25-teardown/leftover-check.txt).
- **Fix:** an administrator added a policy with four read-only actions, limited to `us-east-2`. The deploy account cannot change its own permissions.
- **Proof:** the [second check](../evidence/2026-12-25-teardown/leftover-check-after-iam-fix.txt) ran every item and found nothing left. The [four project IAM roles](../evidence/2026-12-25-teardown/named-lookups.txt) are also gone.
- **Still to test:** a full `terraform destroy` with the current permissions.
- **Lesson:** least privilege has to include the read access needed to prove the work was done. "Access denied" is not the same as "nothing there".

## 3. The teardown script could check the wrong region

- **What happened:** if the script could not read the region from Terraform, it silently used `us-east-1`. The demo ran in `us-east-2`, so it could have checked an empty region and reported no leftovers while resources were still billing.
- **How it was found:** reading the script and comparing its default with the deployed region.
- **Fix:** [the script](../scripts/demo-destroy.sh) now stops if it does not know the region. It also runs its checks when a destroy fails, and treats a check that could not run as a failure.
- **Proof:** commit `f2e53d8`. The failure paths were tested with stand-in commands, not a real failed destroy.
- **Lesson:** a safety check should fail loudly. A wrong "all clear" is worse than an error.

## 4. The README contradicted the evidence

- **What happened:** one part of the README described the deployment while another said nothing had been deployed. The control table still said "not deployed" for controls that had evidence.
- **How it was found:** comparing every README claim with the code and the evidence files.
- **Fix:** one status scale, and an evidence column that also names what is missing. Claims without proof were reworded. For example, the hash manifest is no longer called "tamper-evident", because it is not signed.
- **Proof:** commits `f2e53d8` and `859392a`.
- **Lesson:** documentation is a set of claims, and each one needs evidence.

## 5. The evidence contained the AWS account ID

- **What happened:** four exports included the account ID. It is not a password, but it helps someone target an account.
- **How it was found:** searching all files and the Git history for keys, account IDs and IP addresses. No keys or passwords were found.
- **Fix:** the ID was replaced with a placeholder. The [redaction record](../evidence/2026-12-24/REDACTIONS.md) lists the hashes before and after, so the change is visible. Git history was not rewritten.
- **Proof:** commit `ac79d81`. The new collection script hides these values before saving.
- **Lesson:** clean evidence when it is collected, not after it is published. If evidence must change, record the change.

## 6. The first node size would not launch

- **What happened:** `t3.medium` nodes failed to launch on Free Tier limits (`AsgInstanceLaunchFailures`).
- **How it was found:** during deployment. This comes from my notes; I did not save the error output.
- **Fix:** the nodes moved to `t3.small`, which also costs less.
- **Proof:** the [node group export](../evidence/2026-12-24/SI_CM/eks-nodegroup.json) shows a healthy `t3.small` group. It does not show the earlier failure.
- **Lesson:** save errors as well as successes. Failures are evidence too.

## 7. A hidden character broke the evidence script

- **What happened:** the new collection script could not read the state bucket name, so it could not have checked the bucket or hidden its name. The settings file began with an invisible marker (a byte order mark).
- **How it was found:** testing with stand-in commands before using it on AWS.
- **Fix:** the script handles the marker, and stops if the name cannot be read.
- **Proof:** the fix is part of commit `97caa36`.
- **Lesson:** test the evidence tools too, including how they fail.
