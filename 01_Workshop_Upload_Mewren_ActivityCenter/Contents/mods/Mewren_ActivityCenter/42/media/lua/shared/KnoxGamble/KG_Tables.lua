require "KnoxGamble/KG_Core"
local KG=KnoxGamble
function KG.gameTableSquare(square)
 if not square then return nil end
 if KG.pokerTileOn(square) then
  local t=KG.pokerTableAt(square)
  return t and getCell():getGridSquare(t.x,t.y,t.z) or nil
 end
 return nil -- Only complete casino poker furniture is a game table.
end
function KG.virtualBoard(square)
 local q=KG.gameTableSquare(square);if not q then return nil end
 local id="table:"..q:getX()..","..q:getY()..","..q:getZ()
 return q,{getID=function()return id end}
end
return KG
