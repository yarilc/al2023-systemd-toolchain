"""Release metadata checks: VERSION format and matching CHANGELOG section."""
import re
import unittest
from pathlib import Path

KIT = Path(__file__).resolve().parents[1]


class ReleaseMetadataTests(unittest.TestCase):
    def setUp(self):
        raw = (KIT / 'VERSION').read_bytes()
        self.assertRegex(raw.decode('ascii'), r'\A\d+\.\d+\.\d+\n\Z')
        self.version = raw.decode('ascii').strip()

    def test_changelog_has_version_section(self):
        changelog = (KIT / 'CHANGELOG.md').read_text(encoding='utf-8')
        self.assertRegex(changelog, rf'(?m)^## \[{re.escape(self.version)}\] - \d{{4}}-\d{{2}}-\d{{2}}$')

    def test_build_sh_version_matches(self):
        self.assertIn(f"VERSION='{self.version}'", (KIT / 'build.sh').read_text(encoding='utf-8'))


if __name__ == '__main__':
    unittest.main()
