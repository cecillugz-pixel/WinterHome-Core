"""Smooth carousel navigation assets are real antialiased PNGs, never pixel rectangles."""
from pathlib import Path
import json
import struct
import unittest
import zlib

ROOT=Path(__file__).resolve().parents[2]
ASSETS=ROOT/"assets/activity/42/textures/MewrenActivity"
CODE=(ROOT/"src/modules/activity/client/MAC_Client.lua").read_text(encoding="utf-8")

class CarouselSmoothAssets(unittest.TestCase):
    def test_assets_resolve_from_packaging_map(self):
        mapping=json.loads((ROOT/"config/build/path-map.json").read_text(encoding="utf-8"))
        self.assertEqual(mapping["version"],(ROOT/"VERSION").read_text().strip())
        entries={e["source"]:e["output"] for e in mapping["entries"]}
        for name in ("CarouselChevron_Left","CarouselChevron_Right",
                     "CarouselIndicator_Active","CarouselIndicator_Idle"):
            path=f"assets/activity/42/textures/MewrenActivity/{name}.png"
            self.assertTrue((ROOT/path).is_file())
            self.assertEqual(entries[path],
                f"Contents/mods/Mewren_ActivityCenter/42/media/textures/MewrenActivity/{name}.png")
            self.assertIn('"'+name+'"',CODE)

    def test_antialiased_transparent_pngs(self):
        for name,shape in (
            ("CarouselChevron_Left",(120,132)),
            ("CarouselChevron_Right",(120,132)),
            ("CarouselIndicator_Active",(132,48)),
            ("CarouselIndicator_Idle",(72,48)),
        ):
            payload=(ASSETS/(name+".png")).read_bytes()
            self.assertEqual(payload[:8],b"\x89PNG\r\n\x1a\n")
            w,h,depth,ctype=struct.unpack(">IIBB",payload[16:26])
            self.assertEqual((w,h,depth,ctype),(*shape,8,6))
            self.assertGreater(len(payload),1000)
            pos=8
            compressed=[]
            while pos<len(payload):
                size=struct.unpack(">I",payload[pos:pos+4])[0]
                typ=payload[pos+4:pos+8]
                if typ==b"IDAT":
                    compressed.append(payload[pos+8:pos+8+size])
                pos+=12+size
                if typ==b"IEND":
                    break
            rows=zlib.decompress(b"".join(compressed))
            self.assertEqual(len(rows),h*(w*4+1))
            alphas=[
                rows[y*(w*4+1)+1+x*4+3]
                for y in range(h) for x in range(w)
            ]
            self.assertIn(0,alphas)
            self.assertTrue(any(0<a<255 for a in alphas),"expected soft alpha edges")
            self.assertGreater(max(alphas),160)

    def test_same_button_skin_with_smooth_overlay(self):
        painter=CODE.split('local function drawCarouselArrow(',1)[1].split('local function bannerDotX(',1)[0]
        self.assertIn('drawActivityButtonSurface(ui,x,y,w,h,hovered,pressed)',painter)
        self.assertIn('Theme.DrawTexture(ui,texture,glyphX,glyphY,glyphW,glyphH,',painter)
        self.assertNotIn('for i=0,11 do',painter)
        marker=CODE.split('local function drawIndicatorBar(',1)[1].split('local BODY_BASE_Y',1)[0]
        self.assertIn('Theme.DrawTexture(ui,texture,x,y,w,h,',marker)
        self.assertNotIn('ui:drawRect(',marker)
        for key in ('CAROUSEL_BUTTON={w=54,h=66,inset=14}',
                    'CAROUSEL_INDICATOR={step=34,hitW=30,barH=7,platePadding=16}'):
            self.assertIn(key,CODE)

if __name__=="__main__":
    unittest.main()
