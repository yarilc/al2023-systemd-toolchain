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
REFERENCE_TAG = "kit-ref-6"
REFERENCE_COMMIT = "cff7736f2d79f5a27265720e2cccf6f1cd4af797"
SIBLING = ROOT.parent / "hull-core"
MANIFEST = {
    ".github/scripts/package_kit.py": "7f0138216d08ca9b62416d8d8b9a1cc784eb5b517cc18e57fb7e0d865fc05be1",
    ".github/scripts/privacy.py": "171cd5a8f212656a8470389a1d09bdccead5743878d7283de5a40945ee66784a",
    ".github/workflows/ci.yml": "7f0afa5a87b39a8d448f228a501bd26a364695eb7f741f4ca803b4209a5f28e7",
    ".github/workflows/release.yml": "c7349bfaf6cee517451500e35b2861e33f5bda9c6b9403f48158125fdb932b18",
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
