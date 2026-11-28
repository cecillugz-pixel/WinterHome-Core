"""Explicit category labels and three-format banners, no schedule inference."""
from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[2]
CAT=(ROOT/'src/modules/activity/client/MACE_CatalogPage.lua').read_text(encoding='utf8')
CONTENT=(ROOT/'src/modules/activity/server/MACE_Content.lua').read_text(encoding='utf8')
SERVER=(ROOT/'src/modules/activity/server/MACE_Server.lua').read_text(encoding='utf8')
CLIENT=(ROOT/'src/modules/activity/client/MAC_Client.lua').read_text(encoding='utf8')
DETAIL=(ROOT/'src/modules/activity/client/MACE_JournalPage.lua').read_text(encoding='utf8')
class ExplicitTagTests(unittest.TestCase):
    def test_category_label_only_from_json(self):
        body=CAT.split('local function category(row)',1)[1].split('local function thumb(row)',1)[0]
        self.assertIn('row.categoryLabel',body)
        for forbidden in ['row.schedule','row.kind','row.status','schedule.type','=="DAILY"','=="LIMITED"']:
            self.assertNotIn(forbidden,body)
        self.assertIn('categoryLabel=displayCategory',CONTENT)
        self.assertIn('optionalDisplayText(e.categoryLabel,"categoryLabel")',CONTENT)
        self.assertIn('row.categoryLabel',DETAIL)
        self.assertNotIn('word(cat,tagX+11,y+19,UIFont.Small,{r=.96,g=.82,b=.70,a=1},15,tagW-20)',CAT)
    def test_asset_slots_and_click_navigation(self):
        self.assertIn('row.images.listImage',CAT)
        self.assertIn('row.images.detailImage',DETAIL)
        self.assertIn('row.carousel.enabled',SERVER)
        self.assertIn('if img and slide and not slide.artOnly',CLIENT)
if __name__=='__main__':unittest.main()
