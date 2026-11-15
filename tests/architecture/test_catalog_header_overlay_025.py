"""Catalog overlap and right-hand decorative fade regression tests."""
import unittest
from pathlib import Path
import struct
import zlib
ROOT=Path(__file__).resolve().parents[2]
S=(ROOT/'src/modules/mainline/client/MML_JournalStyle.lua').read_text(encoding='utf-8')
P=(ROOT/'src/modules/activity/client/MACE_CatalogPage.lua').read_text(encoding='utf-8')
MAC=(ROOT/'src/modules/activity/client/MAC_Client.lua').read_text(encoding='utf-8')
class TestCatalogHeaderOverlay(unittest.TestCase):
    def test_shared_art_not_resized_or_repositioned(self):
        self.assertIn('HeaderBottom=px(122)',S)  # other modules unchanged
        self.assertIn('S.ACTIVITY_HEADER_HEIGHT=80',S)
        self.assertIn('S.CATALOG_OVERLAY_TOP=S.ACTIVITY_HEADER_HEIGHT',S)
        self.assertIn('m.HeaderBottom=S.px(S.ACTIVITY_HEADER_HEIGHT,scale)',S)
        self.assertIn('sourceBottom-S.px(4,u)',S)
        self.assertIn('S.header(ui,u,m)',S)
        self.assertNotIn('compact.HeaderBottom',S)
        self.assertIn('ui:setStencilRect(0,0,ui.width,m.HeaderBottom)',S)
        self.assertIn('local top=Style.CATALOG_OVERLAY_TOP',P)
        self.assertIn('Style.CATALOG_OVERLAY_TOP+9',MAC)
    def test_decorative_scene_fades_on_both_sides(self):
        path=ROOT/'assets/activity/42/textures/MewrenActivity/Catalog_Header_TaskScene.png'
        data=path.read_bytes()
        self.assertEqual(data[:8],b"\x89PNG\r\n\x1a\n")
        w,h,depth,color=struct.unpack('>IIBB',data[16:26])
        self.assertEqual((w,h,depth,color),(468,62,8,6))
        at=8;compressed=[]
        while at<len(data):
            size=struct.unpack('>I',data[at:at+4])[0]
            tag=data[at+4:at+8]
            if tag==b'IDAT': compressed.append(data[at+8:at+8+size])
            at+=size+12
            if tag==b'IEND':break
        raw=zlib.decompress(b''.join(compressed))
        stride=w*4;prev=bytearray(stride);pos=0
        alpha={}
        for yy in range(h):
            fil=raw[pos];pos+=1
            curr=bytearray(raw[pos:pos+stride]);pos+=stride
            for i in range(stride):
                left=curr[i-4] if i>=4 else 0
                up=prev[i];diag=prev[i-4] if i>=4 else 0
                if fil==1:pred=left
                elif fil==2:pred=up
                elif fil==3:pred=(left+up)//2
                elif fil==4:
                    p=left+up-diag;da=abs(p-left);db=abs(p-up);dc=abs(p-diag)
                    pred=left if da<=db and da<=dc else up if db<=dc else diag
                else:pred=0
                curr[i]=(curr[i]+pred)&255
            if yy==31:
                alpha={x:curr[x*4+3] for x in (0,375,410,445,467)}
                break
            prev=curr
        self.assertEqual(alpha[0],0)
        self.assertLessEqual(alpha[467],1)
        self.assertGreater(alpha[375],100)
        self.assertLess(alpha[445],alpha[410])
        self.assertIn('px(700)',P)
    def test_shared_header_is_not_faded_into_body_and_catalog_has_gold_divider(self):
        shell=S.split('function S.shell(ui,title,byline)',1)[1].split('function S.styleNav(ui,ids,width)',1)[0]
        self.assertIn('ui:clearStencilRect()',shell)
        self.assertNotIn('S.fade(ui',shell)
        self.assertIn('Style.rule(self,px(0),px(0),px(1208),.88)',P)
        self.assertLess(P.index('Catalog_Header_TaskScene',P.index('function Page:prerender()')),
                        P.index('Style.rule(self,px(0),px(0),px(1208),.88)'))
        self.assertIn('Theme.DrawTexture(ui,"Mainline_Divider"',S)

    def test_catalog_does_not_paint_independent_background(self):
        self.assertNotIn('rect(0,0,1208',P)
        self.assertNotIn('rect(0,0,1208,63',P)
if __name__=='__main__':unittest.main()
