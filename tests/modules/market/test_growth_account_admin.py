"""Regression tests for Market administration of Gunsmith balances."""
import unittest

from test_trade_categories import ROOT, run_lua


class GrowthAccountAdmin(unittest.TestCase):
    def test_server_commands(self):
        source = ROOT / "tests/modules/market/growth_account_admin.lua"
        run_lua(source.read_text(encoding="utf-8"))

    def test_account_page(self):
        source = ROOT / "tests/modules/market/growth_account_ui.lua"
        run_lua(source.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
