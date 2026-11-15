"""Frozen safeguards for the server-driven activity catalog presentation."""
from pathlib import Path
import re
import unittest

ROOT=Path(__file__).resolve().parents[2]
CAT=(ROOT/'src/modules/activity/client/MACE_CatalogPage.lua').read_text(encoding='utf-8')
ENTRY=(ROOT/'src/modules/activity/client/MAC_Client.lua').read_text(encoding='utf-8')

class ActivityCatalogLayout(unittest.TestCase):
    def test_no_nested_frame_or_unrelated_placeholder(self):
        self.assertNotIn('Style.frame(self,0,0',CAT)
        self.assertNotIn('Journal_Header_Activity',CAT)
        self.assertNotIn('Mainline_Scene',CAT)
        self.assertNotIn('Journal_Scene_Activity',CAT)
        self.assertNotIn('CatalogCount',CAT)
        self.assertNotIn('Style.quietButton',CAT)
        self.assertIn('local img=name and Images.imageTexture(name)',CAT)
        self.assertIn('if img then',CAT)
    def test_real_catalog_data_kept(self):
        for source in ['V.catalog()', 'V.label(row.title)', 'V.time(row)', 'V.status(V.code(row),V.effect(row.id) or row)', 'V.unread(row)', 'Images.imageTexture(name)']:
            self.assertIn(source,CAT)
        self.assertIn('self.owner:selectSection("detail",hit.id)',CAT)
        self.assertIn('self.scroll=math.max(0,math.min(self.maxScroll',CAT)
    def test_card_click_and_clipping_share_geometry(self):
        m=re.search(r'local CARD_X,CARD_W,CARD_H,CARD_STEP=(\d+),(\d+),(\d+),(\d+)',CAT)
        self.assertIsNotNone(m)
        x,w,h,step=map(int,m.groups())
        self.assertGreater(w,1000)
        self.assertGreater(step,h)
        self.assertIn('local lx,ly=x/self.unit,y/self.unit',CAT)
        self.assertIn('if lx<CARD_X or lx>CARD_X+CARD_W',CAT)
        self.assertIn('clip(CARD_X,y,CARD_W,CARD_H,function()',CAT)
        self.assertIn('self.hits[#self.hits+1]={id=row.id,y=y,h=CARD_H}',CAT)
    def test_single_back_control_inherits_real_action(self):
        self.assertIn('self.backButton=self:hotspot(28,192,160,43,"back")',ENTRY)
        self.assertIn('local catalog=self.section=="catalog"',ENTRY)
        self.assertIn('tx("BackToLobby","Back to Lobby")',ENTRY)
        self.assertIn('elseif self.section=="catalog" then self:selectSection("lobby")',ENTRY)

if __name__=='__main__': unittest.main()
