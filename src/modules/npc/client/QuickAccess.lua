if isServer() then return end
local N=require "MewrenBandit/API"
local H=require "MewrenInteraction/QuickAccess"
local Presentation=require "MewrenBandit/WorldPresentation"
local Q={buttons=H.buttons};N.QuickAccess=Q
function Q.Resolve(player,i)
 local e=N.Client.Nearby(player)[1];if not e then return end
 local body=N.Client.Body(e)
 local object=body and body:getObject()
 if not object then return end
 return {id=e.id,label=getText("IGUI_WinterHome0844_de1d5dd076fb")..N.Localize(e.name)..getText("IGUI_MewrenBandit_DialogueTitle"),
  distance=(player:getX()-e.position.x)^2+(player:getY()-e.position.y)^2,outline=object,highlight=Presentation.Highlight}
end
H.Register("npc",Q.Resolve,function(player,i,t)N.Client.RequestDialogue(player,t.id)end)
H.Block("npc",function(player,i)
 local a=N.AppearanceEditor and N.AppearanceEditor.current
 local m=N.AdminUI and N.AdminUI.current
 local d=N.InteractionUI and N.InteractionUI.panels[i]
 return N.Client.interacting==true or a~=nil or (m and m:isVisible()) or (d and d:isVisible())
end)
-- Compatibility facade for existing UI integrations.
function Q.Click(i)H.Click(i)end
function Q.Refresh()H.Refresh();Q.buttons=H.buttons end
function Q.Reset()H.Reset();Q.buttons=H.buttons end
return Q
