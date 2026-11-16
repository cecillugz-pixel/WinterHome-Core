"""Third-level Activity Center: layout without invented art or claims."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
DETAIL = (ROOT/'src/modules/activity/client/MACE_JournalPage.lua').read_text(encoding='utf-8')
CATALOG = (ROOT/'src/modules/activity/client/MACE_CatalogPage.lua').read_text(encoding='utf-8')
SHELL = (ROOT/'src/modules/mainline/client/MML_JournalStyle.lua').read_text(encoding='utf-8')

class TestDetailRedesign(unittest.TestCase):
    def test_hero_only_reads_real_configured_banner(self):
        section = DETAIL.split('function Page:prerender()', 1)[1]
        self.assertIn('slide.eventId==row.id and (slide.detailImage or slide.image)', section)
        self.assertIn('poster=Images.imageTexture(slide.detailImage or slide.image)', section)
        self.assertIn('if poster then', section)
        self.assertIn('Style.cover(self,poster,px(hx),px(hy),px(hw),px(hh),1)', section)
        self.assertNotIn('Theme.Texture("Journal_Scene_Activity")', section)
        self.assertNotIn('Theme.Texture("Mainline_Scene")', section)
        self.assertIn('fill(hx,hy,hw,hh,1,.029,.029,.029)', section)
    def test_no_old_five_heavy_subwindows(self):
        section = DETAIL.split('function Page:prerender()', 1)[1]
        self.assertNotIn('Style.frame(self,0,0,self.width,self.height,u)', section)
        self.assertNotIn('panel(20,169,685,152)', section)
        self.assertIn('self.hasLower and 102 or 342', section)
        self.assertIn('self.rewardVisible and 692 or 1168', section)
        self.assertIn('Style.rule(self,px(0),px(0),px(1208),.88)', section)
        self.assertIn('Theme.DrawTexture(self,"Catalog_Header_TaskScene"', section)
        self.assertIn('Style.skin(self,"PosterFrame"', section)
    def test_real_releases_only(self):
        self.assertNotIn('if #cards==0 then cards[1]=', DETAIL)
        self.assertIn('for _,r in ipairs(row.rewardPreview or {})', DETAIL)
        self.assertIn('self.rewardVisible=#previews>0 or self.footerRow~=nil', DETAIL)
        self.assertIn('self.reward:setVisible(self.rewardVisible)', DETAIL)
        self.assertIn('Journal.button(pane,action.url', DETAIL)
        self.assertIn('V.send(url);self.message="";self:rebuild()', DETAIL)
    def test_real_server_progress_not_fictitious_overall(self):
        section = DETAIL.split('function Page:prerender()', 1)[1]
        # Detail objectives own their own progress; no first-goal duplication
        # in the top metadata band. Real server-owned rows are still used.
        self.assertNotIn('self.summaryProgress', DETAIL)
        self.assertIn('self.liveRowsData=V.rows(row.kind,row.id)', DETAIL)
        self.assertIn('self:progress(pane,row,y,width)', DETAIL)
        self.assertNotIn('fakeProgress', DETAIL)
    def test_shared_header_preserved_and_catalog_unchanged(self):
        self.assertIn('S.ACTIVITY_HEADER_HEIGHT=80', SHELL)
        self.assertIn('Style.rule(self,px(0),px(0),px(1208),.88)', CATALOG)
        self.assertIn('self.heading:setVisible(false)', DETAIL)
        self.assertNotIn('S.ACTIVITY_HEADER_HEIGHT=', DETAIL)

if __name__ == '__main__': unittest.main()
