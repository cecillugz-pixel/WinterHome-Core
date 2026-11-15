"""Prevent a separate back-button skin from diverging from the lobby action."""
from pathlib import Path
import re
import unittest

ROOT=Path(__file__).resolve().parents[2]
CODE=(ROOT/'src/modules/activity/client/MAC_Client.lua').read_text(encoding='utf-8')

class UnifiedNavigationButtonTest(unittest.TestCase):
    def test_all_navigation_buttons_share_single_render_function(self):
        helper=CODE.split('local function drawActivityNavButton(',1)[1].split('local function bannerDotX(',1)[0]
        assert 'Style.quietButton(ui,x,y,w,h,hovered,false)' in helper
        assert 'if hovered then ui:drawRect(' in helper
        assert 'Style.text(ui,fitted,' in helper
        assert 'iconKind=="back"' in helper
        assert 'for i=0,2 do' in helper
        # No parallel painters left in the button callbacks or lobby action block.
        back=CODE.split('self.backButton.prerender=function(b)',1)[1].split('self.backButton.render=',1)[0]
        lobby=CODE.split('local fx,fy,fw,fh=LOBBY.footerX',1)[1].split('end\nfunction MAC_ActivityWindow:drawCalendar',1)[0]
        self.assertIn('drawActivityNavButton(b,0,0,b.width,b.height,self.scale,hovered,label,"back")',back)
        self.assertIn('drawActivityNavButton(self,bx,by,bw,bh,self.scale,hovered,',lobby)
        self.assertNotIn('Style.quietButton(',back)
        self.assertNotIn('Style.quietButton(',lobby)
        self.assertNotIn('local text="<  "',back)
        self.assertNotIn('self:center(tx("AllEvents"',lobby)
        self.assertEqual(CODE.count('Style.quietButton(ui,x,y,w,h,hovered,false)'),1)
    def test_same_height_and_preserved_navigation(self):
        self.assertIn('footerH=45',CODE)
        self.assertIn('self.backButton=self:hotspot(28,192,160,45,"back")',CODE)
        self.assertEqual(CODE.count('self.backButton:setHeight(self:sz(45))'),2)
        self.assertIn('self.allButton=self:hotspot(LOBBY.footerX,LOBBY.footerY,LOBBY.footerW,LOBBY.footerH,"all_events")',CODE)
        self.assertIn('if kind=="all_events" then self:selectSection("catalog");return end',CODE)
        self.assertIn('if kind=="back" then self:goBack();return end',CODE)
        self.assertIn('self:selectSection(self.detailReturn=="catalog" and "catalog" or "lobby")',CODE)
        self.assertIn('elseif self.section=="catalog" then self:selectSection("lobby") end',CODE)

if __name__=='__main__': unittest.main()
