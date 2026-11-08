"""Prevent title rarity colors from crashing MCP_Theme's Java DrawText alpha argument."""
from pathlib import Path
from test_title_align import run_lua

ROOT = Path(__file__).resolve().parents[3]
HONOR = ROOT / "src/modules/progression/client/WH_HonorClient.lua"
THEME = ROOT / "src/modules/character/client/MCP_Theme.lua"

STUBS = r"""
isServer=function()return false end
isClient=function()return true end
local function ev()return {Add=function()end}end
Events={OnServerCommand=ev(),OnTick=ev(),OnDisconnect=ev(),OnCreatePlayer=ev(),OnGameStart=ev()}
package.preload['ISUI/ISContextMenu']=function()return true end
package.preload['MewrenActivity/MAC_Transport']=function()
 return {send=function()end,registerClient=function()end}
end
package.preload['MewrenCharacterPanel/MCP_Core']=function()
 return {safe=function(fn,default)local ok,v=pcall(fn);return ok and v or default end}
end
package.preload['MewrenActivity/Mainline/MML_JournalStyle']=function()
 local c={r=1,g=1,b=1,a=1}
 return {colors={Action=c,BorderSoft=c,Text=c,TextMuted=c,TextWeak=c,Danger=c,Success=c}}
end
package.preload['MewrenActivity/MAC_UITheme']=function()return {} end
package.preload['MewrenCharacterPanel/MCP_LevelDigits']=function()
 return {widths={1,1,1,1,1,1,1,1,1,1},spacing=1,height=10}
end
UIFont={Small='small',Medium='medium'}
getTimestamp=function()return 100 end
getTimestampMs=function()return 5000 end
getText=function(x)return x end
getTextManager=function()return {
 getFontHeight=function()return 14 end,
 MeasureStringX=function()return 80 end,
}end
"""

ASSERTIONS = r"""
local H=WinterHomeHonorClient
local T=assert(TestTheme)
local expected={
 [1]={1,.84,.42}, [2]={.90,.73,1}, [3]={.72,.86,1}
}
for rank=1,3 do
 local title={
  board='kills',rank=rank,name='TITLE',claimed=true,expires=999,
  enabled=true,color={r=.2,g=.3,b=.4}
 }
 local c=H.titleColor(title)
 local rgb=expected[rank]
 assert(c and c.a==1, 'missing non-nil alpha for rank '..rank)
 assert(math.abs(c.r-rgb[1])<.001 and math.abs(c.g-rgb[2])<.001
    and math.abs(c.b-rgb[3])<.001, 'rank RGB mismatch')
 local called=0
 local ui={javaObject={DrawText=function(_,font,text,x,y,zoom,r,g,b,a)
  assert(type(a)=='number' and a==1, 'Java DrawText alpha was nil')
  assert(math.abs(r-c.r)<.001 and math.abs(g-c.g)<.001 and math.abs(b-c.b)<.001)
  called=called+1
 end}}
 T.write(ui,'TITLE',100,40,18,c,'center',UIFont.Medium)
 assert(called==1, 'Java DrawText not called')
end
"""

if __name__ == "__main__":
    honor = HONOR.read_text(encoding="utf-8")
    theme = THEME.read_text(encoding="utf-8")
    run_lua(STUBS + "\nassert(load([==[" + honor + "]==]))()\n" +
            "TestTheme=assert(load([==[" + theme + "]==]))()\n" +
            ASSERTIONS)
    print("Title palette: all 3 ranks draw through real MCP_Theme with alpha=1")
