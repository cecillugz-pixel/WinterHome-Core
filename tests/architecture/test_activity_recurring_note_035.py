"""Frozen contracts for non-rewarded recurring notices and explicit tag geometry."""
from pathlib import Path
import json
import unittest
ROOT=Path(__file__).resolve().parents[2]
CONTENT=(ROOT/'src/modules/activity/server/MACE_Content.lua').read_text(encoding='utf-8')
SERVER=(ROOT/'src/modules/activity/server/MACE_Server.lua').read_text(encoding='utf-8')
CLIENT=(ROOT/'src/modules/activity/client/MACE_Client.lua').read_text(encoding='utf-8')
CAT=(ROOT/'src/modules/activity/client/MACE_CatalogPage.lua').read_text(encoding='utf-8')

class RecurringDisplayNoteTests(unittest.TestCase):
    def test_display_and_execution_are_independent(self):
        self.assertIn('display schedule cannot use fixed dates',CONTENT)
        self.assertIn('if e.schedule~=nil then',CONTENT)
        self.assertIn('durationSeconds',CONTENT)
        self.assertIn('statusSource=source',CONTENT)
        self.assertIn('local function publicStates(now)',SERVER)
        self.assertIn('WinterHomeActivityStatusProviders',SERVER)
        self.assertIn('if type(row.timeText)=="string" then return row.timeText end',CLIENT)
        self.assertIn('ALWAYS=true,ONCE=true,DAILY=true,WEEKLY=true',SERVER)
        self.assertNotIn('HOURLY=true',SERVER)
    def test_explicit_carousel_and_independent_artwork(self):
        self.assertIn('images=displayImages',CONTENT)
        self.assertIn('row.carousel.enabled',SERVER)
        self.assertIn('a.carousel.priority>b.carousel.priority',SERVER)
        self.assertIn('row.images.listImage',CAT)
        self.assertNotIn('#slides<5',SERVER)
        self.assertNotIn('banners.json',(ROOT/'src/modules/activity/server/MACE_ConfigFiles.lua').read_text(encoding='utf-8'))
    def test_red_tag_uses_explicit_json_and_real_center(self):
        body=CAT.split('local function category(row)',1)[1].split('local function thumb(row)',1)[0]
        self.assertIn('row.categoryLabel',body)
        self.assertNotIn('row.schedule',body)
        self.assertIn('local textW=Style.width(fitted,UIFont.Small,tagFont)',CAT)
        self.assertIn('tagPixelX+(tagPixelW-textW)/2',CAT)
        self.assertIn('tagPixelY+(tagPixelH-tagFont)/2',CAT)
        self.assertNotIn('word(cat,tagX+11,y+19',CAT)
    def test_i18n_and_example(self):
        for lang in ('CN','CH','EN'):
            d=json.loads((ROOT/f'config/translations/42/shared/{lang}/IG_UI.json').read_text(encoding='utf-8'))
            self.assertIn('IGUI_MewrenEvents_HourlyOnHour',d)
            self.assertIn('%02d',d['IGUI_MewrenEvents_HourlyAtMinute'])
        d=json.loads((ROOT/'docs/examples/hourly_airdrop/wh_hourly_airdrop_onthehour.note.json').read_text(encoding='utf-8'))
        self.assertEqual(d['statusSource'], 'world.airdrop')
        self.assertTrue(d['carousel']['enabled'])
        self.assertEqual(d['categoryLabel']['CN'],'日常活动')
        self.assertNotIn('startTime',d)
        self.assertNotIn('rewards',d)
        self.assertEqual(set(d['images']),{'image','listImage','detailImage','artOnly'})
if __name__=='__main__':unittest.main()
