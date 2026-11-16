"""Detail page reuses catalog chrome and the homepage PosterFrame PNGs."""
import unittest
from pathlib import Path
import json

ROOT=Path(__file__).resolve().parents[2]
DETAIL=(ROOT/"src/modules/activity/client/MACE_JournalPage.lua").read_text(encoding="utf-8")
CAT=(ROOT/"src/modules/activity/client/MACE_CatalogPage.lua").read_text(encoding="utf-8")
WIN=(ROOT/"src/modules/activity/client/MAC_Client.lua").read_text(encoding="utf-8")
SCROLL=(ROOT/"src/modules/activity/client/MAC_TaskJournal.lua").read_text(encoding="utf-8")

class DetailTwoModeLayoutTest(unittest.TestCase):
    def test_detail_navigation_reuses_catalog_art_and_geometry(self):
        shared=[
            'Theme.DrawTexture(self,"Catalog_Header_TaskScene",px(700),px(0),px(468),px(62),.86)',
            'Style.rule(self,px(0),px(0),px(1208),.88)',
            'Style.rule(self,px(24),px(60),px(1152),.74)',
        ]
        for fragment in shared:
            self.assertIn(fragment,CAT)
            self.assertIn(fragment,DETAIL)
        self.assertIn('fill(221,14,1,34,.65,.70,.54,.34)',DETAIL)
        self.assertIn('if catalog or detail then',WIN)
        self.assertIn('self.backButton:setY(self:sz(Style.CATALOG_OVERLAY_TOP+9))',WIN)
        self.assertIn('tx("BackToEvents","Back to Events")',WIN)

    def test_no_overlay_and_all_panels_use_original_posterframe(self):
        self.assertIn('local hx,hy,hw,hh=20,75,1168,165',DETAIL)
        self.assertIn('px(hero and 25 or 11),hero and 1 or .83',DETAIL)
        self.assertIn('Style.skin(self,"PosterFrame"',DETAIL)
        self.assertIn('d.kind=="posterFrame"',SCROLL)
        self.assertIn('kind="posterFrame"',DETAIL)
        self.assertIn('Style.cover(self,poster,px(hx),px(hy),px(hw),px(hh),1)',DETAIL)
        self.assertNotIn('if #cards==0 then cards[1]=',DETAIL)
        # The external 1168x165 actual asset remains the only real hero art.
        self.assertIn('slide.detailImage or slide.image',DETAIL)

    def test_two_adaptive_sections_and_scrolling(self):
        self.assertIn('self.hasLower=self.hasTasks or self.rewardVisible',DETAIL)
        self.assertIn('local infoH=self.hasLower and 102 or 342',DETAIL)
        self.assertIn('if self.hasLower then',DETAIL)
        self.assertIn('if self.hasTasks then',DETAIL)
        self.assertIn('if self.rewardVisible then',DETAIL)
        self.assertIn('self.list:setVisible(self.hasTasks)',DETAIL)
        self.assertIn('self.reward:setVisible(self.rewardVisible)',DETAIL)
        self.assertIn('self.controls:setVisible(self.rewardVisible and self.footerRow~=nil)',DETAIL)
        self.assertIn('self:placeScroll(self.list,36,411',DETAIL)
        self.assertIn('self:placeScroll(self.document,42,307,623,242,12)',DETAIL)
        self.assertLess(75+165,250)
        self.assertLess(250+102,363)
        self.assertLess(363+239,614)
        self.assertLess(250+342,614)

    def test_no_fake_claims_and_ui_translations(self):
        self.assertIn('self.liveRowsData=V.rows(row.kind,row.id)',DETAIL)
        self.assertIn('for _,r in ipairs(row.rewardPreview or {})',DETAIL)
        for locale in ("CN","CH","EN"):
            words=json.loads((ROOT/f"config/translations/42/shared/{locale}/IG_UI.json").read_text(encoding="utf-8"))
            self.assertTrue(words["IGUI_MewrenActivity_DetailTitle"])
            self.assertTrue(words["IGUI_MewrenActivity_BackToEvents"])

if __name__=="__main__":
    unittest.main()
