"""Guard against re-applying world zoom to the UI-pixel name anchor.

Engine-independent regression: the input projection stands in for the native
camera's already-zoomed name position.  The test catches a reintroduction of
Core:getZoom() as getNameCoords's divisor, and checks complete plaque symmetry.
Real B42 zoom transitions still require an in-game check.
"""
from pathlib import Path
from test_title_align import HARNESS, run_lua

ROOT = Path(__file__).resolve().parents[3]
CLIENT = ROOT / "src/modules/titles/client/WH_Overhead.lua"

SIMULATED_NAME_PROJECTION = """
IsoGameCharacter={getNameCoords=function(x,y,z,ox,oy,zoom,v)
 assert(ox==0 and oy==128, 'native head-height offsets changed')
 assert(zoom==1.0, 'BUG: name coordinates divided by changing world camera zoom')
 v.x=screenNameX/zoom
 v.y=screenNameY/zoom
end}
getCore=function()return {getZoom=function()return cameraZoom end}end
"""

ASSERTIONS = r"""
for _,state in ipairs({
 {zoom=.50, x=610, y=330},  -- zoomed-in viewpoint
 {zoom=.75, x=635, y=315},
 {zoom=1.00,x=670, y=350}, -- normal zoom
 {zoom=1.25,x=705, y=375},
 {zoom=1.50,x=730, y=395}, -- zoomed-out viewpoint
 {zoom=2.00,x=790, y=425},
}) do
 cameraZoom=state.zoom
 screenNameX=state.x
 screenNameY=state.y
 calls={rect={},poly={},text={}}
 renderFrame()
 local fg=calls.text[#calls.text]
 assert(fg and fg.x==state.x and fg.y==state.y-35,
  'title must follow the camera name pixel exactly at world zoom '..state.zoom)
 assert(#calls.poly==10, 'plaque shape changed')
 local p=calls.poly[5]
 assert(p.x1+p.x2==2*state.x,'plaque must be centered at zoom '..state.zoom)
 -- This was the old bug: passing world zoom would place a normal x=610
 -- label near x=1220 at 50%, or x=395 at 200%.
 local oldX=state.x/state.zoom
 if state.zoom~=1 then
  assert(math.abs(oldX-fg.x)>2, 'mock must detect the previous double zoom')
 end
end
print('PASS: all six zoom factors, UI pixel name coordinates, centered plaque')
"""


if __name__ == "__main__":
    source = CLIENT.read_text(encoding="utf-8")
    assert "NAME_COORD_UI_ZOOM = 1.0" in source
    assert "Events.OnPostRender.Add(draw)" in source
    assert "getCore():getZoom(0)" not in source
    assert "OnPreUIDraw.Add(draw)" not in source
    assert "getNameAnchor(target)" in source
    harness = HARNESS.replace(
        "IsoGameCharacter={getNameCoords=function(x,y,z,ox,oy,zoom,v)\n"
        " assert(ox==0 and oy==128 and zoom==1)\n"
        " v.x=300;v.y=100\nend}\n", SIMULATED_NAME_PROJECTION
    )
    if harness == HARNESS:
        raise AssertionError("Simulation did not replace native name-coordinate stub")
    run_lua(harness + "\n" + source + "\n" + ASSERTIONS)
