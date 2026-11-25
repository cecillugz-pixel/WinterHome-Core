-- Public NPC map points, styled after UIWorldMap.renderPlayer/renderPlayerName.
-- Transient render overlay: no fake players, persistent user symbols or world scans.
local N=require "MewrenBandit/API"
local M={rows={}}
function M.Clear() M.rows={} end
function M.Replace(rows)
    local out,seen={},{}
    for _,row in ipairs(rows) do
        if type(row)=="table" and type(row.id)=="string" and not seen[row.id]
            and type(row.name)=="string" then
            local p=N.Position(row.position)
            if p then
                seen[row.id]=true
                out[#out+1]={x=p.x,y=p.y,name=N.Localize(row.name)}
            end
        end
    end
    M.rows=out
end
function M.Draw(map)
    if #M.rows==0 then return end
    local api=map.mapAPI
    if not api or not api:getBoolean("Players") then return end
    local w,h=map.width,map.height
    if w<6 or h<6 then return end
    local names=api:getBoolean("PlayerNames")
    local text=names and getTextManager() or nil
    local font=UIFont.Small
    local th=names and text:getFontHeight(font) or 0
    local boxH=math.ceil(th*1.25)
    for _,row in ipairs(M.rows) do
        local x=math.floor(api:worldToUIX(row.x,row.y))
        local y=math.floor(api:worldToUIY(row.x,row.y))
        -- Same six-pixel square as a native player, in gold rather than red.
        -- Only draw fully in the map viewport; no edge bleed or offscreen arrows.
        if x>=3 and x<=w-3 and y>=3 and y<=h-3 then
            map:drawRect(x-3,y-3,6,6,1,1,.72,.12)
            if names and row.name~="" then
                local bw=text:MeasureStringX(font,row.name)+16
                if x-bw/2>=0 and x+bw/2<=w and y+4+boxH<=h then
                    map:drawRect(x-bw/2,y+4,bw,boxH,.5,.5,.5,.5)
                    map:drawTextCentre(row.name,x,y+4+(boxH-th)/2,0,0,0,1,font)
                end
            end
        end
    end
end
function M.Install()
    if M.installed then return end
    require "ISUI/Maps/ISWorldMap"
    require "ISUI/Maps/ISMiniMap"
    local function hook(class)
        local render=class.render
        class.render=function(self,...)
            if render then render(self,...) end
            M.Draw(self)
        end
    end
    hook(ISWorldMap)
    hook(ISMiniMapInner)
    M.installed=true
end
return M
