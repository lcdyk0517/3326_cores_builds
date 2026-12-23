"""Helper scripts that are executed directly must be executable in git.

A fresh clone only has the modes git records, so a helper that merely happens to
be executable in someone's working tree fails with "Permission denied" (Rust
linker wrapper, Hypseus compiler wrapper) on every other machine.
"""
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
EXECUTABLE = (
    "build.sh", "build-rm.sh", "install.sh",
    "scripts/rust-linker-aarch64.sh", "scripts/sdk-cc.sh",
    "scripts/finalize_glibc242_runtime.sh", "scripts/build_krkr2_deps.sh",
)


class ModeTests(unittest.TestCase):
    def test_directly_executed_scripts_are_executable_in_git(self):
        listing = subprocess.run(["git", "ls-files", "-s", "--", *EXECUTABLE], cwd=ROOT,
                                 capture_output=True, text=True)
        if listing.returncode != 0 or not listing.stdout.strip():
            self.skipTest("not a git checkout")
        modes = {line.split("\t", 1)[1]: line.split()[0] for line in listing.stdout.splitlines()}
        for script in EXECUTABLE:
            with self.subTest(script=script):
                self.assertEqual(modes.get(script), "100755", f"{script} must be mode 100755 in git")


if __name__ == "__main__":
    unittest.main()
