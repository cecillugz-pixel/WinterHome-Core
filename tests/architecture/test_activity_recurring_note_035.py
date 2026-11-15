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
    def test_note_schedule_is_display_only_and_does_not_require_fake_dates(self):
        self.assertIn('schedule=true,images=true,categoryLabel=true',CONTENT)
        self.assertIn('s.type=="HOURLY" or s.type=="DAILY"',CONTENT)
        self.assertIn('display schedule cannot use fixed dates',CONTENT)
        self.assertIn('if e.schedule~=nil then',CONTENT)
        self.assertIn('check(type(s.minute)=="number"',CONTENT)
        self.assertIn('if s.type=="DAILY" then',CONTENT)
        self.assertIn('return "active"',CLIENT)
        self.assertIn('if row.kind=="note" and row.schedule then',CLIENT)
        self.assertIn('if period.minute==0 then return tx("HourlyOnHour") end',CLIENT)
        self.assertIn('return tx("Daily").." "..string.format("%02d:%02d"',CLIENT)
        # Never expand the executor's supported reward-activity schedule list.
        self.assertIn('ALWAYS=true,ONCE=true,DAILY=true,WEEKLY=true',SERVER)
        self.assertNotIn('HOURLY=true',SERVER)
    def test_image_binding_is_from_definition_or_legacy_banner(self):
        self.assertIn('images=displayImages',CONTENT)
        self.assertIn('image/listImage/detailImage required',CONTENT)
        self.assertIn('if source==nil then source={slides={}} end',SERVER)
        self.assertIn('local pictures=event.images',SERVER)
        self.assertIn('not byEvent[event.id] and #slides<5',SERVER)
        self.assertIn('for i,row in ipairs(source.slides)',SERVER)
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
        self.assertEqual(d['schedule'], {'type':'HOURLY','minute':0})
        self.assertEqual(d['categoryLabel']['CN'],'日常活动')
        self.assertNotIn('startTime',d)
        self.assertNotIn('rewards',d)
        self.assertEqual(set(d['images']),{'image','listImage','detailImage','artOnly'})
if __name__=='__main__':unittest.main()
