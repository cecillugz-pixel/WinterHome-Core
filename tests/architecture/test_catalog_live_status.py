"""Regression checks for the Activity Center's recurring schedule/status contract."""
from pathlib import Path
import json
import unittest

ROOT = Path(__file__).resolve().parents[2]
CLIENT = (ROOT / "src/modules/activity/client/MACE_Client.lua").read_text(encoding="utf-8")
CATALOG = (ROOT / "src/modules/activity/client/MACE_CatalogPage.lua").read_text(encoding="utf-8")
CONTENT = (ROOT / "src/modules/activity/server/MACE_Content.lua").read_text(encoding="utf-8")

class LiveActivityStatusTest(unittest.TestCase):
    def test_airdrop_uses_existing_world_event_protocol(self):
        for fragment in [
            'WORLD_MODULE="MewrenWorldEvents"',
            'command=="State"',
            'command=="Started" or command=="Updated"',
            'command=="Ended"',
            'event.phase=="spawned"',
            'worldAirdropActive and "active" or "not_started"',
            'sendClientCommand(player,WORLD_MODULE,"Request",{})',
            'Events.OnServerCommand.Add(onWorldEventCommand)',
        ]:
            self.assertIn(fragment, CLIENT)
        self.assertIn('row.id=="wh_hourly_airdrop_onthehour"', CLIENT)
        self.assertIn('row.statusSource=="world.airdrop"', CLIENT)
        self.assertIn('"only world.airdrop is currently supported"', CONTENT)

    def test_daily_phase_and_time_rendering(self):
        for fragment in [
            'localMinute<hours.startMinute then return "not_started"',
            'localMinute>=hours.endMinute then return "ended"',
            'return tx("Daily").." | "..first.." - "..last',
            'tx("Hourly").." | "..detail',
        ]:
            self.assertIn(fragment, CLIENT)
        self.assertIn('local code=V.code(row)', CATALOG)
        self.assertIn('or code=="market_unavailable" then return "upcoming"', CATALOG)
        self.assertIn('C.TextMuted,20,565', CATALOG)
        self.assertIn('bg={a=.94,r=.19,g=.19,b=.19}', CATALOG)
        self.assertIn('if code=="notice" then return tx("TextOnly") end', CLIENT)

    def test_localizations_and_example_contract(self):
        for locale in ("CN","CH","EN"):
            path=ROOT / f"config/translations/42/shared/{locale}/IG_UI.json"
            data=json.loads(path.read_text(encoding="utf-8"))
            for key in ("Hourly","OnTheHour","MinuteMark"):
                self.assertIn("IGUI_MewrenEvents_"+key,data)
        sample=json.loads((ROOT / "docs/examples/hourly_airdrop/wh_hourly_airdrop_onthehour.note.json").read_text(encoding="utf-8"))
        self.assertEqual(sample["statusSource"],"world.airdrop")

if __name__=="__main__":
    unittest.main()
