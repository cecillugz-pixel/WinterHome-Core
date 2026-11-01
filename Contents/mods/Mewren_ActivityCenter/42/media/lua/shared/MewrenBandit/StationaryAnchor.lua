-- Compatibility boundary for existing distance checks and business contexts.
-- This is a plain coordinate reference, not an IsoGameCharacter or world entity.
local A={}
local methods={}
function methods:getX()return self.definition.position.x end
function methods:getY()return self.definition.position.y end
function methods:getZ()return self.definition.position.z end
function methods:isDead()return false end
function methods:getOnlineID()return -1 end
function methods:getSquare()
    local p=self.definition.position;local cell=getCell()
    return cell and cell:getGridSquare(math.floor(p.x),math.floor(p.y),p.z)
end
function A.New(definition)
    return setmetatable({stationaryAnchor=true,definition=definition},{__index=methods})
end
return A
