"""Market UI request correlation and legacy pending-assets regression."""
import unittest

from test_trade_categories import ROOT, run_lua


class TradeUIRegression(unittest.TestCase):
    def test_trade_ui_and_pending_assets(self):
        source = (ROOT / "tests/modules/market/trade_ui_regression.lua").read_text(encoding="utf-8")
        run_lua(source)


if __name__ == "__main__":
    unittest.main()
