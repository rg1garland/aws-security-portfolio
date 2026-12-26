# Plan of action and milestones (POA&M)

[poam.csv](poam.csv) tracks evidence that is empty, failed or missing until someone proves the gap is fixed. It supports CA-5 (NIST SP 800-53 Rev. 5) and 3.12.2 (NIST SP 800-171 Rev. 2).

## How it works

```sh
python scripts/poam.py evidence/2026-12-24 --owner "Your Name" --target 2027-01-31
```

[scripts/poam.py](../scripts/poam.py) opens an entry when an evidence file:

- is empty,
- contains `CHECK FAILED` or an AWS error, or
- is listed in the manifest but missing.

It only adds rows, and skips files that already have an entry. It never edits or closes one.

## Closing an entry

A person closes an entry by editing `poam.csv`: set **Status** to `Closed` with the date, and put the path of the new evidence in **Closure evidence**. The original evidence file stays in place, so the problem and the fix are both visible.

## Limits

- It finds missing evidence. It cannot tell whether a file with content proves that a control works.
- Controls come from a short list in the script. A file that is not on the list is marked "Needs review".
- This is a demonstration, not an official CMMC POA&M, which has its own rules and deadlines.

## Tests

```sh
python -m unittest discover tests
```
