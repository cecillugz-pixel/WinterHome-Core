if isServer() then return end
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"
local G={panels={}}
local Panel=ISPanel:derive("MewrenInteractionChoices")
function Panel:new(player,i,data,activate)
 local w=math.min(500,getPlayerScreenWidth(i)-24);local h=math.min(340,getPlayerScreenHeight(i)-32)
 local o=ISPanel.new(self,getPlayerScreenLeft(i)+(getPlayerScreenWidth(i)-w)/2,getPlayerScreenTop(i)+(getPlayerScreenHeight(i)-h)/2,w,h)
 o.player=player;o.num=i;o.data=data;o.activate=activate;o.wantKeyEvents=true
 o.backgroundColor={r=.06,g=.065,b=.07,a=.97};return o
end
function Panel:createChildren()
 ISPanel.createChildren(self)
 self.rows=ISScrollingListBox:new(16,52,self.width-32,self.height-108);self.rows:initialise();self.rows:instantiate();self.rows.itemheight=32
 self.rows:setOnMouseDownFunction(self,function(p,row)p.activate(row);p:Close()end)
 for _,row in ipairs(self.data.actions)do self.rows:addItem(row.label,row)end
 self:addChild(self.rows)
 self.closeButton=ISButton:new(self.width-106,self.height-44,90,28,getText("IGUI_MewrenCasino_UI_024"),self,self.Close)
 self.closeButton:initialise();self.closeButton:instantiate();self:addChild(self.closeButton)
end
function Panel:render()ISPanel.render(self);self:drawText(self.data.label,16,16,1,.9,.65,1,UIFont.Medium)end
function Panel:prerender()
 ISPanel.prerender(self)
 if getTimestampMs()>=(self.nextCheck or 0)then self.nextCheck=getTimestampMs()+450;if not self.data.valid()then self:Close()end end
end
function Panel:onKeyRelease(k)if k==Keyboard.KEY_ESCAPE then self:Close()end end
function Panel:Close()self:setVisible(false);self:removeFromUIManager();G.panels[self.num]=nil end
function G.Open(player,i,data,activate)
 if G.panels[i]then G.panels[i]:Close()end
 local p=Panel:new(player,i,data,activate);p:initialise();p:instantiate();p:addToUIManager();G.panels[i]=p;return p
end
Events.OnGameStart.Add(function()for _,p in pairs(G.panels)do p:Close()end;G.panels={}end)
return G
