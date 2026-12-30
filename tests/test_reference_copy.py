"""Check that the shared kit release files equal the hull reference copy.

The files under .github/ come unchanged from the hull monorepo's
toolchain-kit/ at the kit-ref tag below; fix a defect there first, tag it,
then copy it here with hull's tools/propagate_kit.py. When a sibling hull
checkout is present, the copy is also compared with the tag's tree.
"""

import hashlib
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
REFERENCE_TAG = "kit-ref-9"
REFERENCE_COMMIT = "ca79dca2f0242907ffb941ab823a4268ca16af91"
SIBLING = ROOT.parent / "hull"
MANIFEST = {
    ".github/scripts/package_kit.py": "e7ec64d2426c9e65669fb39daf570572b07b4beebb06166f00324036ffe64ef1",
    ".github/scripts/privacy.py": "12d4d4e44ef0f4feb9a9effd7a71b58a0eb7cf4f6866d43b54e827376e0dd423",
    ".github/workflows/ci.yml": "7f3bcb5b9b6fca7b2319e4028b56760364e0e17ad20c059f84ef98ac53620a00",
    ".github/workflows/release.yml": "1b09b26cca4962ce3c6997a6d3e1168b43c86cf75c1a22c6ae562754ceb905c2",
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
            self.skipTest("no sibling hull checkout")
        result = subprocess.run(
            ["git", "rev-parse", "--verify", "--quiet", f"refs/tags/{REFERENCE_TAG}^{{commit}}"],
            cwd=SIBLING,
            capture_output=True,
            text=True,
        )
        if result.returncode != 0:
            self.skipTest(f"{REFERENCE_TAG} is not in the sibling hull checkout")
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
