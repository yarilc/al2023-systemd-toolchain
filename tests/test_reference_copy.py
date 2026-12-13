"""Check that the shared kit release files equal the hull-core reference copy.

The files under .github/ come unchanged from hull-core toolchain-kit/ at the
kit-ref tag below; fix a defect there first, tag it, then copy it here with
hull-core's tools/propagate_kit.py. When a sibling hull-core checkout is
present, the copy is also compared with the tag's tree.
"""

import hashlib
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
REFERENCE_TAG = "kit-ref-4"
REFERENCE_COMMIT = "5647ecca525a3b03c76dd6b9efaac1486d72884f"
SIBLING = ROOT.parent / "hull-core"
MANIFEST = {
    ".github/scripts/package_kit.py": "77104b5247004e8a4d8f4b68d6c220363b0c1c7e83da73b8cdfdc74c079257f4",
    ".github/workflows/ci.yml": "6ce7d77b1393e925a9bd601b63834d81bf4075ce4db7776bdb7427bc38758539",
    ".github/workflows/release.yml": "c5f900265408f777ce47cf32eaad6882e29fb0c2e185b9a98b8192962d85af96",
}


class ReferenceCopyTests(unittest.TestCase):
    def test_github_tree_matches_the_manifest(self):
        present = sorted(
            str(path.relative_to(ROOT))
            for path in (ROOT / ".github").rglob("*")
            if path.is_file() and "__pycache__" not in path.parts
        )
        self.assertEqual(present, sorted(MANIFEST), "the .github/ file set differs from the reference copy")
        for rel, digest in MANIFEST.items():
            with self.subTest(file=rel):
                self.assertEqual(
                    hashlib.sha256((ROOT / rel).read_bytes()).hexdigest(), digest, f"{rel} differs from {REFERENCE_TAG}"
                )

    def test_sibling_reference_tag(self):
        if not (SIBLING / ".git").exists():
            self.skipTest("no sibling hull-core checkout")
        result = subprocess.run(
            ["git", "rev-parse", "--verify", "--quiet", f"refs/tags/{REFERENCE_TAG}^{{commit}}"],
            cwd=SIBLING,
            capture_output=True,
            text=True,
        )
        if result.returncode != 0:
            self.skipTest(f"{REFERENCE_TAG} is not in the sibling hull-core checkout")
        self.assertEqual(result.stdout.strip(), REFERENCE_COMMIT)
        for rel, digest in MANIFEST.items():
            with self.subTest(file=rel):
                blob = subprocess.run(
                    ["git", "show", f"{REFERENCE_COMMIT}:toolchain-kit/{rel}"],
                    cwd=SIBLING,
                    capture_output=True,
                    check=True,
                ).stdout
                self.assertEqual(hashlib.sha256(blob).hexdigest(), digest)


if __name__ == "__main__":
    unittest.main()
