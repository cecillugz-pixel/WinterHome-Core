if isServer() then return end
local N=require "MewrenBandit/API"
local Renderer=require "MewrenBandit/StationaryRenderer"
local Plates={}
-- Draw behind normal UI so labels never capture clicks or cover counter windows.
function Plates.Draw()
    if not isIngameState() or not N.Client then return end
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
                local body=N.Client.Body(entry)
                if body and not body:isDead() and N.Binding(body) and Renderer.IsReady(i,entry.id)
                    and N.Near(player,{x=body:getX(),y=body:getY(),z=body:getZ()},24) then
                    local square=body:getSquare()
                    if square and square:isCanSee(i) then
                        local label=N.Localize(entry.name)
                        if type(label)=="string" and label~="" then
                            local x=isoToScreenX(i,body:getX(),body:getY(),body:getZ())
                            local y=isoToScreenY(i,body:getX(),body:getY(),body:getZ())-140/zoom-height
                            local half=text:MeasureStringX(font,label)/2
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

