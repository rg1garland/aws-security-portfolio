# Evidence index: 2026-12-24 bundle

Region: `us-east-2`. Control numbers are NIST SP 800-53 Rev. 5 / NIST SP 800-171 Rev. 2.

| File | Captured (UTC) | Control | What it shows | What it does not show |
|---|---|---|---|---|
| `AC_SC/eks-cluster.json` | 2026-12-25 03:11:42 | SC-28 / 3.13.16, AU-12 / 3.3.1 | Secrets encrypted with a KMS key; API, audit and authenticator logs on | The API endpoint IP allowlist; any log records |
| `AC_SC/auth-can-i.txt` | 2026-12-25 03:13:58 | None (empty) | Nothing | Kubernetes permissions |
| `AC_SC/networkpolicies.txt` | 2026-12-25 03:13:58 | None (empty) | Nothing | That a default-deny policy existed |
| `AU/vpc-flow-logs.json` | 2026-12-25 03:11:49 | AU-12 / 3.3.1 | Flow log active for all VPC traffic, using its own role | Any flow log records; retention |
| `SI_CM/ecr-repo.json` | 2026-12-25 03:11:51 | RA-5 / 3.11.2 | Scan-on-push enabled, tags immutable | A pushed image or scan results |
| `SI_CM/eks-nodegroup.json` | 2026-12-25 03:11:44 | CM-2 / 3.4.1 | Two healthy `t3.small` nodes | The failed `t3.medium` launch |
| `SI_CM/nodes-wide.txt` | 2026-12-25 03:11:46 | SC-7 / 3.13.1 | Nodes have no external IP | Subnet routing |
| `SI_CM/pods-all.txt` | 2026-12-25 03:11:47 | None | Only `kube-system` pods were running | The portfolio app |
| `SI_CM/recent-events.txt` | 2026-12-25 03:14:00 | None | Kubernetes events from cluster startup | Audit records: these are operational events |
| `SI_CM/tf-outputs.json` | 2026-12-25 03:11:53 | CM-2 / 3.4.1 | Terraform outputs for the deployed stack | Encryption of the Terraform state |

## Collection limits

- **Times** are the file creation times on the collecting computer. The exports do not contain a capture time.
- **Commands** were not recorded, so they are not listed. Error output was not saved either.
- **`auth-can-i.txt` is empty.** Likely cause: the command failed and its error was not saved. The next file was created 0.16 seconds later, too fast for a normal cluster request.
- **`networkpolicies.txt` is empty.** Likely cause: no policies existed. `kubectl` prints "No resources found" as an error message, which is not saved to the file.
- **`recent-events.txt` was moved** from `AU` to `SI_CM` on 2026-12-25 because it is not audit evidence. Its contents did not change.

## Check the hashes

The manifest shows whether a file differs from the listed hash. It is not signed, so it does not prove who made the files or prevent someone from replacing both a file and its hash.

From this folder in PowerShell:

```powershell
Import-Csv manifest-sha256.csv | ForEach-Object {
  [pscustomobject]@{ Path = $_.Path; Match = (Get-FileHash $_.Path).Hash -eq $_.Hash }
}
```
