"""Regression tests for the conservative stage-two compatibility auditor."""
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
import phase2_audit as audit
from validate import load_mapping


class AuditContracts(unittest.TestCase):
    def test_forwarder_is_detected(self):
        kind, target = audit.classify('-- legacy\nreturn require "MewrenTrading/ui/bootstrap"\n')
        self.assertEqual(kind, "PURE_FORWARD")
        self.assertEqual(target, "MewrenTrading/ui/bootstrap")

    def test_guard_is_not_removal_approval(self):
        kind, _ = audit.classify('-- retired but shadows old menu\nreturn\n')
        self.assertEqual(kind, "INERT_GUARD")

    def test_complex_not_misclassified(self):
        self.assertEqual(audit.classify('Events.OnTick.Add(function() end)')[0], "EXECUTABLE_OR_COMPLEX")

    def test_each_runtime_path_remains_unique(self):
        rows = load_mapping()
        self.assertEqual(len(rows), len(set(destination for _, destination in rows)))

    def test_stage5_retired_casino_test_context_not_published(self):
        rows = dict((o, s) for s, o in load_mapping())
        root = "Contents/mods/Mewren_ActivityCenter/42/media/lua/"
        self.assertNotIn(root + "client/MewrenActivity/Mainline/MML_CasinoTestContext.lua", rows)
        self.assertNotIn(root + "server/MewrenActivity/Mainline/MML_QuickClaimTest.lua", rows)

    def test_npc_compat_duplicate_sources(self):
        lookup = dict((o, s) for s, o in load_mapping())
        root = "Contents/mods/Mewren_ActivityCenter/42/media/lua/client/"
        self.assertEqual(lookup[root + "MewrenBandit/Theme.lua"],
                         lookup[root + "MewrenIntegrated/NPC/Theme.lua"])
        self.assertEqual(lookup[root + "MewrenBandit/InteractionUI.lua"],
                         lookup[root + "MewrenIntegrated/NPC/InteractionUI.lua"])


if __name__ == "__main__":
    unittest.main()
