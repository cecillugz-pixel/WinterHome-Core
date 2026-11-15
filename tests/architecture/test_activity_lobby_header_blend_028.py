"""The activity lobby blends into black without changing the shared header art."""
import unittest
from pathlib import Path

ROOT=Path(__file__).resolve().parents[2]
S=(ROOT/'src/modules/mainline/client/MML_JournalStyle.lua').read_text(encoding='utf-8')
MAC=(ROOT/'src/modules/activity/client/MAC_Client.lua').read_text(encoding='utf-8')
CAT=(ROOT/'src/modules/activity/client/MACE_CatalogPage.lua').read_text(encoding='utf-8')

class TestLobbyHeaderBlend(unittest.TestCase):
    def test_shared_header_height_art_and_caption_positions_stay_unchanged(self):
        self.assertIn('S.ACTIVITY_HEADER_HEIGHT=80', S)
        self.assertIn('S.px(122,u) or m.HeaderBottom', S)
        self.assertIn('sourceBottom-S.px(4,u)', S)
        self.assertIn('TitleX=px(112),TitleY=px(11)', S)
        self.assertIn('BylineX=px(112),BylineY=px(49)', S)
    def test_only_lobby_has_vertical_black_blend_and_black_body(self):
        header=S.split('function S.header(ui,u,m,kind)',1)[1].split('function S.shell(ui,title,byline)',1)[0]
        shell=S.split('function S.shell(ui,title,byline)',1)[1].split('function S.styleNav(ui,ids,width)',1)[0]
        self.assertIn('domain=="activity" and ui.kind=="events" and ui.section=="lobby"',header)
        self.assertIn('S.fade(ui,0,top,ui.width,bottom-top,canvas,0,1,false)',header)
        self.assertIn('ui:drawRect(0,bottom-seal,ui.width,seal,1,canvas.r,canvas.g,canvas.b)',header)
        self.assertNotIn('ui.section=="lobby"',shell)
        lobby=MAC.split('function MAC_ActivityWindow:drawLobby()',1)[1].split('function MAC_ActivityWindow:drawCalendar(d)',1)[0]
        self.assertIn('local top=self.shellMetrics.HeaderBottom',lobby)
        self.assertIn('self:drawRect(inset,top,self.width-inset*2,self.height-top-inset,1,.012,.012,.012)',lobby)
        self.assertIn('if eventChrome then ui:setStencilRect(0,0,ui.width,m.HeaderBottom) end',shell)
    def test_catalog_divider_and_other_event_views_unmodified(self):
        self.assertIn('Style.rule(self,px(0),px(0),px(1208),.88)',CAT)
        self.assertIn('self:drawHeader()',MAC)
        self.assertIn('Style.cover(self,img,sx,sy,sw,sh,1)',MAC)
        self.assertIn('Style.skin(self,"PosterFrame",sx,sy,sw,sh,self:sz(25),1)',MAC)

if __name__=='__main__':
    unittest.main()
