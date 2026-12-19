if isServer() then return end
local N=require "MewrenBandit/API"
local Plates={}
-- Draw behind normal UI so labels never capture clicks or cover counter windows.
local function _hasAny(t)
    if type(t)~="table" then return false end
    for _ in pairs(t) do return true end
    return false
end
function Plates.Draw()
    if not isIngameState() or not N.Client or not _hasAny(N.Client.entries) then return end
    local text=getTextManager()
    local font=UIFont.Small
    local height=text:getFontHeight(font)
    for i=0,getNumActivePlayers()-1 do
        local player=getSpecificPlayer(i)
        if player and not player:isDead() then
            local left,top=getPlayerScreenLeft(i),getPlayerScreenTop(i)
            local right,bottom=left+getPlayerScreenWidth(i),top+getPlayerScreenHeight(i)
            local zoom=math.max(0.1,getCore():getZoom(i))
            for _,entry in pairs(N.Client.entries) do
                local body=entry.logicalReady and N.Near(player,entry.position,N.Stationary.radius) and N.Client.Body(entry)
                if body and N.Binding(body) then
                    local square=body:getSquare()
                    if square and square:isCanSee(i) then
                        if entry._whPlateRaw ~= entry.name or entry._whPlateFont ~= font then
                            entry._whPlateRaw = entry.name
                            entry._whPlateFont = font
                            local loc = N.Localize(entry.name)
                            if type(loc)=="string" and loc~="" then
                                entry._whPlateLabel = loc
                                entry._whPlateHalf = text:MeasureStringX(font,loc)/2
                            else
                                entry._whPlateLabel = false
                                entry._whPlateHalf = 0
                            end
                        end
                        local label=entry._whPlateLabel
                        if label then
                            local x=isoToScreenX(i,body:getX(),body:getY(),body:getZ())
                            local y=isoToScreenY(i,body:getX(),body:getY(),body:getZ())-140/zoom-height
                            local half=entry._whPlateHalf
                            if x-half>=left+1 and x+half<=right-1 and y>=top+1 and y+height<=bottom-1 then
                                text:DrawStringCentre(font,x+1,y+1,label,0,0,0,0.95)
                                text:DrawStringCentre(font,x,y,label,1,0.9,0.55,1)
                            end
                        end
                    end
                end
            end
        end
    end
end
Events.OnPreUIDraw.Add(Plates.Draw)
return Plates

