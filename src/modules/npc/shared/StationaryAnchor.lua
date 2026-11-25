-- World carrier identity: inspired by InteractiveNPCs/WorldObjectUtils.lua.
-- Resolve the real map object afresh, never cache Java objects across chunk loads.
local A={KEY="WinterHomeNPCWorld",VERSION=1,APPEARANCE_FORMAT=2}
function A.Square(p)
    local cell=getCell()
    return p and cell and cell:getGridSquare(math.floor(p.x),math.floor(p.y),math.floor(p.z))
end
function A.Tag(object)
    if not object or not instanceof(object,"IsoMannequin") then return nil end
    local md=object:getModData();local tag=md and md[A.KEY]
    if type(tag)=="table" and tag.version==A.VERSION and type(tag.id)=="string" then return tag end
end
function A.Find(d)
    local square=A.Square(d and d.position)
    if not square then return nil,"unloaded" end
    local list=square:getObjects();local found
    for i=0,list:size()-1 do
        local object=list:get(i);local tag=A.Tag(object)
        if tag and tag.id==d.id then
            if found then return nil,"duplicate",square end
            found=object
        end
    end
    return found,found and "found" or "missing",square
end
function A.Ready(d)
    local object,status=A.Find(d)
    if not object then return nil,status end
    if A.Tag(object).revision~=(d.appearanceRevision or 0) then return nil,"appearance_pending" end
    return object,"found"
end
-- Retain only the small coordinate/identity adapter expected by the business APIs.
-- Its getSquare resolves the actual carrier and fails closed if removed.
local methods={}
function methods:getX()return self.definition.position.x end
function methods:getY()return self.definition.position.y end
function methods:getZ()return self.definition.position.z end
function methods:isDead()return false end
function methods:getOnlineID()return -1 end
function methods:getObject()return A.Ready(self.definition) end
function methods:getSquare()
    local object=self:getObject()
    return object and object:getSquare()
end
function A.New(definition)
    return setmetatable({stationaryAnchor=true,definition=definition},{__index=methods})
end
return A
