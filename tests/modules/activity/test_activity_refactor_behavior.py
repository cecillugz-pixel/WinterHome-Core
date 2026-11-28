"""Run Lua 5.1 behavioral unit tests for Activity Center & Shared Assets."""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = Path(__file__).resolve().with_suffix(".lua")

class ActivityRefactorBehaviorTests(unittest.TestCase):
    def test_lua_behavioral_suite(self):
        lua = shutil.which("lua5.1") or shutil.which("lua")
        if not lua:
            self.skipTest("lua5.1/lua not available")
        res = subprocess.run([lua, str(SCRIPT)], cwd=str(ROOT), capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, f"Lua test failed:\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}")
        self.assertIn("PASS test_activity_refactor_behavior", res.stdout)

if __name__ == "__main__":
    unittest.main()
