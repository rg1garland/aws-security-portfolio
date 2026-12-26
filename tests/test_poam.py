"""Run with: python -m unittest discover tests"""

import csv
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
import poam  # noqa: E402


class PoamTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.folder = self.root / "evidence"
        self.folder.mkdir()
        self.csv = self.root / "poam.csv"

    def add(self):
        return poam.add_entries(self.folder, poam=self.csv, root=self.root)

    def test_healthy_file_is_not_flagged(self):
        (self.folder / "good.txt").write_text("all fine")
        self.assertEqual(self.add(), [])
        self.assertFalse(self.csv.exists())

    def test_empty_file_gets_its_control(self):
        (self.folder / "auth-can-i.txt").write_bytes(b"")
        row = self.add()[0]
        self.assertEqual((row["ID"], row["Control"], row["Status"]), ("POAM-001", "AC-6 / 3.1.5", "Open"))

    def test_file_with_only_an_encoding_marker_is_empty(self):
        (self.folder / "blank.txt").write_bytes(b"\xff\xfe")
        self.assertIn("empty", self.add()[0]["Weakness"])

    def test_failed_checks_in_utf8_and_utf16(self):
        (self.folder / "a.txt").write_text("CHECK FAILED  one\nnone  two\nCHECK FAILED  three")
        (self.folder / "b.txt").write_text("An error occurred (AccessDenied)", encoding="utf-16")
        weaknesses = [row["Weakness"] for row in self.add()]
        self.assertEqual(weaknesses, ["a.txt: contains 2 failed check(s)", "b.txt: contains 1 failed check(s)"])

    def test_file_missing_from_either_manifest_type(self):
        (self.folder / "manifest-sha256.csv").write_text('"Hash","Path"\n"x","gone1.json"\n')
        (self.folder / "manifest-sha256.txt").write_text("x  gone2.txt\n")
        rows = self.add()
        self.assertEqual(len(rows), 2)
        self.assertTrue(all("missing" in row["Weakness"] for row in rows))

    def test_unknown_file_needs_review(self):
        (self.folder / "other.txt").write_bytes(b"")
        self.assertEqual(self.add()[0]["Control"], "Needs review")

    def test_second_run_adds_nothing_and_keeps_hand_edits(self):
        (self.folder / "a.txt").write_bytes(b"")
        self.add()
        edited = self.csv.read_text().replace("Open", "Closed").rstrip("\n")
        self.csv.write_text(edited)
        self.assertEqual(self.add(), [])
        self.assertEqual(self.csv.read_text(), edited)
        # A new problem goes on its own line, and the closed row stays closed.
        (self.folder / "b.txt").write_bytes(b"")
        self.add()
        with self.csv.open(newline="") as file:
            rows = list(csv.DictReader(file))
        self.assertEqual([(r["ID"], r["Status"]) for r in rows], [("POAM-001", "Closed"), ("POAM-002", "Open")])

    def test_real_evidence_gives_exactly_three_problems(self):
        found = [path.name for name in ("2026-12-24", "2026-12-25-teardown")
                 for path, _ in poam.scan(ROOT / "evidence" / name)]
        self.assertEqual(found, ["auth-can-i.txt", "networkpolicies.txt", "leftover-check.txt"])


if __name__ == "__main__":
    unittest.main()
