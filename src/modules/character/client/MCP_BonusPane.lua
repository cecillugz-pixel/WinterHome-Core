require 'ISUI/ISPanel'
local MCP=require 'MewrenCharacterPanel/MCP_Core'
local B=require 'MewrenCharacterPanel/MCP_Bonuses'
local T=require 'MewrenCharacterPanel/MCP_Theme'
local Native=require 'MewrenCharacterPanel/MCP_NativeUI'
local C=T.colors
local Pane=ISPanel:derive('MCPBonusPane')
local function text(key,fallback)
 local value=key and getText(key)
 return value and value~=key and value or fallback or ''
end
function Pane:new(x,y,w,h,owner)
 local o=ISPanel.new(self,x,y,w,h);o.owner=owner;o.background=false;o.scrollY=0
 return o
end
function Pane:onMouseWheel(delta)
 self.scrollY=math.max(0,math.min(self.maxScroll or 0,self.scrollY-delta*32))
 Native.hideTooltip(self);return true
end
function Pane:onMouseMoveOutside()Native.hideTooltip(self)end
function Pane:prerender()
 T.panel(self,0,0,self.width,self.height)
 local pad,w=20,self.width-40
 T.write(self,text('UI_MCP_Bonuses','Bonuses'),pad,16,24,C.text,nil,UIFont.Medium)
 T.rect(self,pad,48,28,2,C.action,.85)
 local snapshot=self.owner.bonusSnapshot
 if not snapshot then
  self.cachedSnapshot=nil;self.rows=nil;self.nextExpiry=nil
  T.write(self,T.fit(text(self.owner.readOnly and 'UI_MCP_BonusUnrecorded' or 'UI_MCP_BonusLoading',''),w,UIFont.Small,20),pad,70,20,C.muted)
  Native.hideTooltip(self);return
 end
 local now=MCP.BonusClient.now(snapshot,self.owner)
 if self.cachedSnapshot~=snapshot or (self.nextExpiry and now>=self.nextExpiry) then
  self.cachedSnapshot=snapshot;self.nextExpiry=nil
  self.rows=B.aggregate(snapshot.contributions,now)
  for _,source in ipairs(snapshot.contributions or {}) do
   local expiry=source.expiresAt
   if expiry and expiry>now and (not self.nextExpiry or expiry<self.nextExpiry) then self.nextExpiry=expiry end
  end
 end
 local rows=self.rows
 local rowH=56;local top,bottom=64,self.height-66;local room=math.max(1,bottom-top)
 self.maxScroll=math.max(0,#rows*rowH-room);self.scrollY=math.min(self.scrollY,self.maxScroll)
 self:setStencilRect(1,top,self.width-2,room)
 local hover
 for i,row in ipairs(rows)do
  local y=top+(i-1)*rowH-self.scrollY
  if y+rowH>top and y<bottom then
   local value=B.format(row);local valueW=T.measure(value,UIFont.Medium,23)
   T.write(self,T.fit(text(row.labelKey,row.label),w-valueW-16,UIFont.Small,20),pad,y+16,20,C.muted)
   T.write(self,value,pad+w,y+14,23,row.value>=0 and C.action or C.health,'right',UIFont.Medium)
   T.rect(self,pad,y+rowH-1,w,1,C.border,.28)
   local mx,my=self:getMouseX(),self:getMouseY()
   if self:isMouseOver()and mx>=pad and mx<=pad+w and my>=math.max(top,y)and my<math.min(bottom,y+rowH)then hover=row end
  end
 end
 self:clearStencilRect()
 if #rows==0 then
  local key=#(snapshot.unavailable or {})>0 and 'UI_MCP_BonusPartial' or 'UI_MCP_BonusEmpty'
  T.write(self,T.fit(text(key,''),w,UIFont.Small,20),pad,80,20,C.muted)
 end
 local footer=self.owner.bonusOffline and 'UI_MCP_BonusOffline' or (#(snapshot.unavailable or {})>0 and 'UI_MCP_BonusPartial' or 'UI_MCP_BonusHint')
 T.write(self,T.fit(text(footer,''),w,UIFont.Small,18),pad,self.height-42,18,C.muted)
 if self.maxScroll>0 then
  local thumb=math.max(24,room*room/(#rows*rowH))
  T.rect(self,self.width-5,top+(room-thumb)*self.scrollY/self.maxScroll,3,thumb,C.action,.7)
 end
 if hover then
  local details={}
  for _,source in ipairs(hover.sources)do
   local label=text(source.sourceKey,source.source)
   local line=label..' / '..source.sourceName..': '..B.format(source)
   if source.expiresAt then
    local seconds=math.max(0,math.floor(source.expiresAt-MCP.BonusClient.now(snapshot,self.owner)))
    line=line..' ('..getText('UI_MCP_BonusMinutes',tostring(math.ceil(seconds/60)))..')'
   end
   details[#details+1]=line
  end
  if hover.scope=='active_skills'then details[#details+1]=text('UI_MCP_BonusXPScope','')end
  if hover.scopeKey then details[#details+1]=text(hover.scopeKey,'')end
  if hover.unit=='points'then details[#details+1]=text('UI_MCP_BonusPoints','')end
  if self.owner.bonusOffline then details[#details+1]=text('UI_MCP_BonusOffline','')end
  Native.showTooltip(self,text(hover.labelKey,hover.label),table.concat(details,' <LINE> '),getMouseX()+16,getMouseY()+18)
 else Native.hideTooltip(self)end
end
return Pane
