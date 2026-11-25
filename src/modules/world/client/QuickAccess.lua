-- NPC/casino proximity HUD. Match the existing BusStop button without modifying BusStop.
if isServer() then return end
if MewrenInteractionQuickAccess then return MewrenInteractionQuickAccess end
local H={providers={},blockers={},buttons={},targets={},nextCheck=0,width=238,height=40,bottom=252}
local U=require "MewrenIntegrated/NPC/UI"
local T=require "MewrenActivity/Mainline/MML_JournalStyle"
MewrenInteractionQuickAccess=H
function H.Label(value,width)
 -- Reuse the existing UTF-8-safe clipping routine for Chinese NPC names.
 return U.Clip(value,width,UIFont.Small)
end
function H.Register(key,resolve,activate)H.providers[key]={resolve=resolve,activate=activate}end
function H.Block(key,fn)H.blockers[key]=fn end
function H.Blocked(player,i)
 if not player or player:isDead() or not isIngameState() then return true end
 for _,fn in pairs(H.blockers) do if fn(player,i) then return true end end
 return false
end
local function clearOutline(i,t)
 if not t or not t.outline then return end
 if t.highlight then t.highlight(i,t.outline,false)
 elseif t.outline.setOutlineHighlight then t.outline:setOutlineHighlight(i,false) end
end
function H.Choose(player,i)
 local best
 for key,p in pairs(H.providers) do
  local t=p.resolve(player,i)
  if t then
   t.provider=key;t.distance=t.distance or 0
   if not best or t.distance<best.distance or (t.distance==best.distance and (key..t.id)<(best.provider..best.id)) then best=t end
  end
 end
 return best
end
function H.Hide(i)
 clearOutline(i,H.targets[i]);H.targets[i]=nil
 if H.buttons[i] then H.buttons[i]:setVisible(false) end
end
function H.Click(i)
 local player=getSpecificPlayer(i);local old=H.targets[i]
 if not old or H.Blocked(player,i) then return end
 local p=H.providers[old.provider];local fresh=p and p.resolve(player,i)
 if not fresh or fresh.id~=old.id then H.Hide(i);return end
 H.Hide(i);p.activate(player,i,fresh)
end
function H.Refresh()
 local now=getTimestampMs();if now<H.nextCheck then return end
 H.nextCheck=now+450
 for i in pairs(H.buttons)do if i>=getNumActivePlayers() then H.Hide(i) end end
 for i=0,getNumActivePlayers()-1 do
  local player=getSpecificPlayer(i)
  if H.Blocked(player,i) then H.Hide(i)
  else
   local t=H.Choose(player,i)
   if not t then H.Hide(i)
   else
    local old=H.targets[i]
    local changed=not old or old.id~=t.id or old.provider~=t.provider or old.outline~=t.outline or old.highlight~=t.highlight
    if changed then
     clearOutline(i,old)
     if t.highlight and t.outline then t.highlight(i,t.outline,true) end
    end
    H.targets[i]=t
    local b=H.buttons[i]
    if not b then
     require "ISUI/ISButton"
     b=ISButton:new(0,0,H.width,H.height,"",{i=i},function(target)H.Click(target.i)end)
     b:initialise();b:instantiate();b:addToUIManager();H.buttons[i]=b
     b:setDisplayBackground(false)
     b.prerender=function(button) T.DrawButton(button) end
     b.render=function(button)
      local c=T.ButtonTextColor(button)
      button:drawTextCentre(button.macLabel or "",button.width/2,
       math.floor((button.height-getTextManager():getFontHeight(UIFont.Small))/2),
       c.r,c.g,c.b,c.a,UIFont.Small)
     end
    end
    local measured=getTextManager():MeasureStringX(UIFont.Small,t.label)+38
    local w=math.min(math.max(H.width,measured),getPlayerScreenWidth(i)-20)
    b:setWidth(w);b:setX(getPlayerScreenLeft(i)+math.floor((getPlayerScreenWidth(i)-w)/2))
    b:setY(getPlayerScreenTop(i)+math.max(10,getPlayerScreenHeight(i)-H.bottom))
    b.macLabel=H.Label(t.label,w-22);b:setTitle(b.macLabel);b.tooltip=t.label;b:setEnable(t.enabled~=false);b:setVisible(true)
   end
  end
 end
end
function H.Tick()
 H.Refresh()
 -- Outline is a render-side flag; touch only the chosen NPC, never the player.
 for i,t in pairs(H.targets)do
  local player=getSpecificPlayer(i)
  if H.Blocked(player,i) then H.Hide(i)
  elseif not t.highlight and t.outline and t.outline.setOutlineHighlight then
   t.outline:setOutlineHighlightCol(i,.1,.85,1,1);t.outline:setOutlineHighlight(i,true)
  end
 end
end
function H.Reset()
 for i,b in pairs(H.buttons)do H.Hide(i);b:removeFromUIManager()end
 H.buttons={};H.targets={};H.nextCheck=0
end
Events.OnTick.Add(H.Tick);Events.OnGameStart.Add(H.Reset)
return H
