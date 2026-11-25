-- Native world placement, following vanilla ISMoveableSpriteProps.
-- Human base scripts follow IZHumanMannequin's mannequin script format.
-- No character, temporary object, AI, health, overlay, or Java agent.
local W=require "MewrenBandit/StationaryAnchor"
local Appearance=require "MewrenBandit/StationaryAppearance"
local Poses=require "MewrenBandit/WorldPoses"
local M={}
function M.Direction(d)
    local p,t=d.position,d.facing
    if not t then return IsoDirections.S end
    local dx,dy=t.x-p.x,t.y-p.y;local ax,ay=math.abs(dx),math.abs(dy)
    if ax+ay<0.0001 then return IsoDirections.S end
    if ax>ay*2.414214 then return dx>0 and IsoDirections.E or IsoDirections.W end
    if ay>ax*2.414214 then return dy>0 and IsoDirections.S or IsoDirections.N end
    if dx>0 then return dy>0 and IsoDirections.SE or IsoDirections.NE end
    return dy>0 and IsoDirections.SW or IsoDirections.NW
end
function M.Remove(object)
    local square=object and object:getSquare()
    if not square or not W.Tag(object) then return false end
    square:transmitRemoveItemFromSquare(object)
    return true
end
function M.Create(d,square)
    local desc=Appearance.Build(d)
    local female=desc:isFemale()
    local sex=female and "Female" or "Male"
    local hv=desc:getHumanVisual()
    local skin=hv:getSkinTexture()
    local skinIndex=tonumber(tostring(skin):match("Body0([1-5])$"))
    if not skinIndex then skinIndex=math.max(1,math.min(5,(hv:getSkinTextureIndex() or 0)+1)) end
    local script=Poses.Resolve(d.pose,sex..string.format("%02d",skinIndex))
    local sprite=getSprite(female and "location_shop_mall_01_65" or "location_shop_mall_01_68")
    if not sprite then error("NPC mannequin sprite unavailable") end
    local object=IsoMannequin.new(getCell(),square,sprite)
    object:setSquare(square)
    object:setMannequinScriptName(script)
    if object:getMannequinScriptName()~=script then error("NPC mannequin script unavailable: "..script) end
    object:getHumanVisual():copyFrom(hv)
    object:getHumanVisual():setSkinTextureName(sex.."Body"..string.format("%02d",skinIndex))
    -- setMannequinScriptName initializes the native inventory. Never leave
    -- its generated clothing behind: save() wears every container item again.
    local container=object:getContainer()
    if not container then error("NPC mannequin inventory unavailable") end
    container:clear()
    local worn=object:getWornItems();worn:clear()
    local source=desc:getWornItems()
    for i=0,source:size()-1 do
        local row=source:get(i);local item=row:getItem()
        if item then worn:setItem(row:getLocation(),item) end
    end
    -- Only the editor's newly instantiated items are persisted; no player items.
    for i=0,worn:size()-1 do container:AddItem(worn:get(i):getItem()) end
    object:setForwardIsoDirection(M.Direction(d))
    object:getModData()[W.KEY]={version=W.VERSION,id=d.id,revision=d.appearanceRevision or 0,
        pose=Poses.Effective(d.pose),appearanceFormat=W.APPEARANCE_FORMAT}
    return object
end
function M.Place(d,square,previous)
    -- Construct before touching the previous native object. On publication
    -- failure remove only our new object, never a normal mannequin.
    local object=M.Create(d,square)
    local added=false
    local ok,why=pcall(function()
        square:AddSpecialObject(object);added=true
        if isServer() then object:transmitCompleteItemToClients() end
        if previous then
            if not M.Remove(previous) then error("old carrier removal refused") end
        end
    end)
    if not ok then
        if added then pcall(M.Remove,object) end
        error(why)
    end
    return object
end
function M.Face(d,object)
    if not object or not W.Tag(object) then return end
    local dir=M.Direction(d)
    if object:getForwardIsoDirection()~=dir then object:rotate(dir) end
end
return M
