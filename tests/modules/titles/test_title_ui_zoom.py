"""Simulate live camera zoom while plaque text/background render in final UI pixels.

The native Java name-coordinate conversion is mocked at six zoom factors; its
returned pixel coordinates change with the camera while the title pixel size
must stay fixed.  This does not replace a real Build 42 graphical test.
"""
from pathlib import Path
from test_title_align import HARNESS, run_lua

ROOT = Path(__file__).resolve().parents[3]
CLIENT = ROOT / "src/modules/titles/client/WH_Overhead.lua"

OLD_NATIVE = """IsoGameCharacter={getNameCoords=function(x,y,z,ox,oy,zoom,v)
 assert(ox==0 and oy==128 and zoom==1)
 v.x=300;v.y=100
end}"""
NEW_NATIVE = """IsoGameCharacter={getNameCoords=function(x,y,z,ox,oy,zoom,v)
 assert(ox==0 and oy==128, 'native name height/offset changed')
 assert(math.abs(zoom-cameraZoom)<.00001, 'native projection must receive camera zoom')
 v.x=screenNameX;v.y=screenNameY
end}"""

OLD_CORE = "getCore=function()return {getZoom=function()return 1 end}end"
NEW_CORE = "getCore=function()return {getZoom=function()return cameraZoom end}end"

ASSERTIONS = r"""
for _,z in ipairs({0.50, 0.75, 1.0, 1.25, 1.5, 2.0}) do
 cameraZoom=z
 -- These coordinates stand in for the camera-projected native player name
 -- position; they intentionally vary with the camera in two directions.
 screenNameX=math.floor(420 + (z-1)*95)
 screenNameY=math.floor(210 + (z-1)*65)
 calls={rect={},poly={},text={}}
 renderFrame()
 local title=calls.text[#calls.text]
 assert(title and title.x==screenNameX and title.y==screenNameY-35,
   'title must exactly follow native name center at zoom '..z)
 assert(#calls.text==4 and #calls.poly==10, 'four fixed-size text passes and plaque')
 -- The 80px measured title + 28px padding is a fixed 108px plaque, even
 -- though the native name anchor is moving with the world zoom.
 local top=calls.poly[5]
 local width=top.x2-top.x1+14
 assert(width==108, 'plaque size must not depend on world zoom')
 assert(top.x1+top.x2==screenNameX*2, 'centering must follow native name')
 assert(calls.rect[1].w==86, 'top trim must keep its original pixel size')
end
print('PASS: screen UI layer, six zoom factors, fixed plaque/font metrics, moving native anchor')
"""

if __name__ == "__main__":
    source = CLIENT.read_text(encoding="utf-8")
    assert "Events.OnPreUIDraw.Add(draw)" in source
    assert "Events.OnPostRender.Add(draw)" not in source
    assert "getNameAnchor(target, zoom)" in source
    assert "zoom, nativeCoord)" in source
    data = HARNESS
    assert OLD_NATIVE in data and OLD_CORE in data, "test scaffold changed"
    data = data.replace(OLD_NATIVE, NEW_NATIVE).replace(OLD_CORE, NEW_CORE)
    run_lua(data + "\n" + source + "\n" + ASSERTIONS)
