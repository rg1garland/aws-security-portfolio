"""Open a POA&M entry for each evidence file that is empty, failed or missing.

    python scripts/poam.py evidence/2026-12-24 --owner "Name" --target 2027-01-31

The script only adds rows to the end of poam/poam.csv. It never edits or closes
one: a person does that, with a link to proof.
"""

import argparse
import csv
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
POAM = ROOT / "poam" / "poam.csv"

COLUMNS = ["ID", "Weakness", "Control", "Source file", "Date found",
           "Planned fix", "Owner", "Target date", "Status", "Closure evidence"]

# Text that means a command failed instead of returning evidence.
FAILURE_SIGNS = ["CHECK FAILED", "An error occurred ("]

# File name -> (NIST SP 800-53 Rev. 5 / 800-171 Rev. 2 control, planned fix).
CONTROLS = {
    "auth-can-i.txt": (
        "AC-6 / 3.1.5",
        "Export Kubernetes permissions again and save any error output."),
    "networkpolicies.txt": (
        "SC-7 / 3.13.1",
        "Deploy the app, export the default-deny policy and test that outbound traffic is blocked."),
    "leftover-check.txt": (
        "CM-8 / 3.4.1",
        "Give the deployer the missing read permissions and run the check again."),
}
UNKNOWN = ("Needs review", "Needs review")


def read_text(path):
    """Read a file. PowerShell saves UTF-16, most other tools save UTF-8."""
    data = path.read_bytes()
    encoding = "utf-16" if data[:2] in (b"\xff\xfe", b"\xfe\xff") else "utf-8-sig"
    return data.decode(encoding, errors="replace")


def listed_files(folder):
    """Return the file paths named in the folder's manifest."""
    names = []
    csv_manifest = folder / "manifest-sha256.csv"
    txt_manifest = folder / "manifest-sha256.txt"
    if csv_manifest.exists():
        rows = csv.DictReader(read_text(csv_manifest).splitlines())
        names += [row["Path"] for row in rows]
    if txt_manifest.exists():
        # Each line is: hash, two spaces, file name.
        names += [line.split(maxsplit=1)[1] for line in read_text(txt_manifest).splitlines() if line.strip()]
    return names


def find_problem(path):
    """Return a description of what is wrong with a file, or None if it looks fine."""
    if not path.exists():
        return "listed in the manifest but missing"
    text = read_text(path)
    if not text.strip():
        return "empty"
    failed_lines = [line for line in text.splitlines()
                    if any(sign in line for sign in FAILURE_SIGNS)]
    if failed_lines:
        return f"contains {len(failed_lines)} failed check(s)"
    return None


def scan(folder):
    """Return (path, problem) for every bad evidence file in a folder."""
    # Notes and manifests describe the evidence; they are not evidence.
    paths = {p for p in folder.rglob("*")
             if p.is_file() and p.suffix != ".md" and not p.name.startswith("manifest-")}
    paths |= {folder / name for name in listed_files(folder)}
    results = [(path, find_problem(path)) for path in sorted(paths)]
    return [(path, problem) for path, problem in results if problem]


def add_entries(folder, poam=POAM, root=ROOT, owner="Unassigned", target="Not set"):
    """Append a row for each new problem and return the new rows."""
    existing = list(csv.DictReader(read_text(poam).splitlines())) if poam.exists() else []
    known = {row["Source file"] for row in existing}
    number = max((int(row["ID"].split("-")[1]) for row in existing), default=0)

    new_rows = []
    for path, problem in scan(folder):
        source = path.relative_to(root).as_posix()
        if source in known:
            continue
        number += 1
        control, fix = CONTROLS.get(path.name, UNKNOWN)
        new_rows.append({
            "ID": f"POAM-{number:03d}",
            "Weakness": f"{path.name}: {problem}",
            "Control": control,
            "Source file": source,
            "Date found": date.today().isoformat(),
            "Planned fix": fix,
            "Owner": owner,
            "Target date": target,
            "Status": "Open",
            "Closure evidence": "",
        })

    if new_rows:
        poam.parent.mkdir(parents=True, exist_ok=True)
        needs_newline = bool(existing) and not poam.read_bytes().endswith(b"\n")
        # "a" means append: existing rows cannot be changed.
        with poam.open("a", newline="", encoding="utf-8") as file:
            if needs_newline:
                file.write("\n")
            writer = csv.DictWriter(file, fieldnames=COLUMNS, lineterminator="\n")
            if not existing:
                writer.writeheader()
            writer.writerows(new_rows)
    return new_rows


def main():
    parser = argparse.ArgumentParser(description="Open POA&M entries for empty or failed evidence.")
    parser.add_argument("folder", type=Path, help="evidence folder to scan")
    parser.add_argument("--owner", default="Unassigned")
    parser.add_argument("--target", default="Not set", help="target date, YYYY-MM-DD")
    args = parser.parse_args()

    folder = args.folder.resolve()
    # A mistyped folder must not look like a clean result.
    if not folder.is_dir():
        parser.error(f"not a folder: {args.folder}")
    if not folder.is_relative_to(ROOT):
        parser.error("the folder must be inside this repository")

    rows = add_entries(folder, owner=args.owner, target=args.target)
    for row in rows:
        print(f"Opened {row['ID']}  {row['Weakness']}  [{row['Control']}]")
    print(f"New entries: {len(rows)}")


if __name__ == "__main__":
    main()
