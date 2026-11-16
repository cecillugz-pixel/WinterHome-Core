"""Everyday money-effect time windows must show the daily clock, not long validity dates."""
from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[2]
CLIENT=(ROOT/'src/modules/activity/client/MACE_Client.lua').read_text(encoding='utf-8')
CORE=(ROOT/'src/modules/activity/shared/MACE_Core.lua').read_text(encoding='utf-8')
EFFECTS=(ROOT/'src/modules/activity/server/MACE_Effects.lua').read_text(encoding='utf-8')
class DailyWindowDisplayTest(unittest.TestCase):
    def test_effect_ui_displays_daily_clock_before_date_range(self):
        s=CLIENT.split('local function timeText(row)',1)[1].split('function C.request(force)',1)[0]
        self.assertLess(s.index('if row.kind=="effect" then'),s.index('if row.startAt and row.endAt then'))
        self.assertIn('local h=(effect(row.id) or row).dailyHours',s)
        self.assertIn('return tx("Daily").." | "..first.." - "..last,{first,last}',s)
        self.assertIn('clock(h.startMinute),clock(h.endMinute)',s)
    def test_backend_reward_multiplier_unmodified(self):
        self.assertIn('function C.effectInHours(event,now)',CORE)
        self.assertIn('minute>=event.dailyHours.startMinute and minute<event.dailyHours.endMinute',CORE)
        self.assertIn('local factor=E.multiplier(getTimestamp())',EFFECTS)
        self.assertIn('amount*c.factor',EFFECTS)
if __name__=='__main__':unittest.main()
