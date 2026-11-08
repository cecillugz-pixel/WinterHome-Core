"""World-FBO inverse-zoom test for the *jitter-free*, approved OnPostRender path.

The B42 camera-synced name anchor is mocked at multiple pan positions. The
framebuffer-to-screen composition applies scale (1 / cameraZoom) to the
OnPostRender draws. We verify that the resulting title center, pixel size,
border, color and tier dots remain constant in final screen pixels.
This is a model of the offscreen compositor, NOT a physical B42 test.
"""
from pathlib import Path
from test_title_align import HARNESS, run_lua

ROOT = Path(__file__).resolve().parents[3]
CLIENT = ROOT / "src/modules/titles/client/WH_Overhead.lua"
NATIVE_OLD = """IsoGameCharacter={getNameCoords=function(x,y,z,ox,oy,zoom,v)
 assert(ox==0 and oy==128 and zoom==1)
 v.x=300;v.y=100
end}"""
NATIVE_NEW = """IsoGameCharacter={getNameCoords=function(x,y,z,ox,oy,zoom,v)
 assert(ox==0 and oy==128 and zoom==cameraZoom,
  'must keep original native camera synchronized name anchor')
 v.x=nameCenterX;v.y=nameTopY
end}"""
CORE_OLD = "getCore=function()return {getZoom=function()return 1 end}end"
CORE_NEW = "getCore=function()return {getZoom=function()return cameraZoom end}end"
TEXT_OLD = """ DrawStringCentre=function(_,font,x,y,label,r,g,b,a)
  assert(font=='small')
  table.insert(calls.text,{x=x,y=y,label=label,r=r,g=g,b=b,a=a})
 end,"""
TEXT_NEW = """ DrawStringCentre=function(_,font,x,y,label,r,g,b,a)
  assert(font=='small')
  table.insert(calls.text,{x=x,y=y,label=label,r=r,g=g,b=b,a=a,scale=1,center=true})
 end,
 DrawString=function(_,font,x,y,fontZoom,label,r,g,b,a)
  assert(font=='small' and fontZoom==cameraZoom,
   'use the B42 font scaling overload, not unscaled Centre')
  table.insert(calls.text,{x=x,y=y,label=label,r=r,g=g,b=b,a=a,scale=fontZoom,center=false})
 end,"""

CHECKS = r"""
for _,state in ipairs({
 {zoom=.50,x=610,y=230},
 {zoom=.75,x=580,y=255},
 {zoom=1.0,x=555,y=280},
 {zoom=1.25,x=530,y=315},
 {zoom=1.5,x=495,y=325},
 {zoom=2.0,x=470,y=350},
}) do
 for pan=0,2 do
  cameraZoom=state.zoom
  nameCenterX=state.x+pan*101
  nameTopY=state.y+pan*67
  calls={rect={},poly={},text={}}
  renderFrame()
  assert(#calls.text==4,'text should render four title layers')
  local t=calls.text[#calls.text]
  local finalCenterX = t.center and t.x or
    t.x/state.zoom + 40
  local finalTextY = t.y/state.zoom
  assert(math.abs(finalCenterX-nameCenterX)<.0001,
    'anchor drift during world zoom/pan: '..state.zoom)
  assert(math.abs(finalTextY-(nameTopY-35))<.0001,
    'text baseline drift during world zoom/pan: '..state.zoom)
  -- The font should have final scale = 1 independent of map zoom.
  assert(math.abs(t.scale/state.zoom-1)<.0001,
    'font size must not change with map zoom')
  assert(t.label=='生存大师','title text changed')
  assert(#calls.poly >= 10, 'all five bevel layers must be retained')
  local top=calls.poly[5]
  assert(math.abs((top.x1+top.x2)/state.zoom-2*nameCenterX)<.0001,
    'black-gold border must remain centered at any zoom')
  assert(math.abs((top.x2-top.x1)/state.zoom-94)<.0001,
    'black-gold border must keep a fixed pixel width at any zoom')
  assert(math.abs((top.y1/state.zoom)-(nameTopY-40))<.0001,
    'black-gold border top must follow text at any zoom')
  if state.zoom==1 then
   assert(#calls.rect==9,'unchanged 100pct original renderer trim/dots')
   assert(t.center,'use original DrawStringCentre at 100pct')
  else
   assert(#calls.rect==0, 'fractional zoom should draw float quad trims')
   assert(not t.center,'fractional zoom must use font zoom overload')
  end
  local dots=0
  for _,p in ipairs(calls.poly) do
    local width=(p.x2-p.x1)/state.zoom
    if width>0 and width<=5.0001 then dots=dots+1 end
  end
  if state.zoom~=1 then
   assert(dots>=3,'rank pips must still be painted at zoom '..state.zoom)
  end
  assert(math.abs(t.r-.90)<.001 and math.abs(t.g-.73)<.001
       and math.abs(t.b-1)<.001,'rank2 color changed')
 end
end
print('PASS: six zoom levels x three camera pans, constant font, border, title anchor, rank pips')
"""


if __name__ == "__main__":
    source = CLIENT.read_text(encoding="utf-8")
    assert "Events.OnPostRender.Add(draw)" in source
    assert "Events.OnPreUIDraw.Add(draw)" not in source
    assert "IsoGameCharacter.getNameCoords" in source
    assert "IsoCamera.frameState" not in source
    assert "tm:DrawString(FONT" in source
    assert "worldPaint:renderPoly" in source and "worldPaint:renderRect" in source
    harness=HARNESS
    for old,new in [(NATIVE_OLD,NATIVE_NEW),(CORE_OLD,CORE_NEW),(TEXT_OLD,TEXT_NEW)]:
        assert old in harness, "original jitter-free harness contract changed"
        harness=harness.replace(old,new)
    run_lua(harness + "\n" + source + "\n" + CHECKS)
