require "ISUI/ISPanel"
local MCP=require "MewrenCharacterPanel/MCP_Core"
local P=require "MewrenCharacterPanel/MCP_Profile"
local T=require "MewrenCharacterPanel/MCP_Theme"
local C=T.colors
local Pages={}
MCP.ProfilePages=Pages
local Skills=ISPanel:derive("MCPSkillCards")
Pages.Skills=Skills
function Skills:new(x,y,w,h)
    local o=ISPanel.new(self,x,y,w,h)
    o.background=false;o.groups={};o.cards={};o.scrollY=0;o.total=0
    return o
end
function Skills:refresh(player)
    self.groups,self.total=P.skills(player)
    self:layoutCards()
end
-- Use native category IDs so localization cannot change the column order.
local skillPlacement={
    combat={1,1},melee={1,1},firearm={1,2},crafting={2,1},
    physicalcategory={3,1},survivalist={3,2},farmingcategory={3,3},
}
function Skills:layoutCards()
    local columns=self.width>=900 and 3 or 2
    local gap,pad=14,self.height<620 and 10 or 14
    local cardW=math.floor((self.width-gap*(columns-1))/columns)
    local rowH=self.height<620 and 26 or 34
    local ordered,extra={},{}
    for i,g in ipairs(self.groups) do
        local placement=skillPlacement[tostring(g.id):lower()]
        if placement then
            ordered[#ordered+1]={group=g,column=placement[1],rank=placement[2],index=i}
        else extra[#extra+1]=g end
    end
    table.sort(ordered,function(a,b)
        if a.column~=b.column then return a.column<b.column end
        if a.rank~=b.rank then return a.rank<b.rank end
        return a.index<b.index
    end)
    local bottoms={};for i=1,columns do bottoms[i]=46 end
    self.cards={};self.maxBottom=46
    local function shortest()
        local column=1
        for j=2,columns do if bottoms[j]<bottoms[column] then column=j end end
        return column
    end
    local function place(g,column)
        local height=42+#g.rows*rowH+pad
        local card={x=(column-1)*(cardW+gap),y=bottoms[column],w=cardW,h=height,group=g,rowH=rowH}
        card.metrics=Skills.rowLayout(card)
        self.cards[#self.cards+1]=card
        bottoms[column]=bottoms[column]+height+gap
        self.maxBottom=math.max(self.maxBottom,bottoms[column]-gap)
    end
    for _,entry in ipairs(ordered) do
        -- At narrow widths keep combat/crafting anchored, then fit the remaining
        -- categories in two columns. Normal widths use the requested three lanes.
        place(entry.group,entry.column<=columns and entry.column or shortest())
    end
    -- Additional mod categories remain visible below the native categories.
    for _,g in ipairs(extra) do place(g,shortest()) end
    self.maxScroll=math.max(0,self.maxBottom-self.height)
    self.scrollY=math.max(0,math.min(self.scrollY,self.maxScroll))
end
function Skills.rowLayout(card)
    local measured=0
    for _,row in ipairs(card.group.rows) do measured=math.max(measured,T.measure(row.name,UIFont.Small,19)) end
    local labelW=math.max(38,math.min(measured,104,card.w-224))
    local cellW=math.max(7,math.min(14,math.floor((card.w-28-labelW-12-54-10-18)/10)))
    return {labelW=labelW,barX=14+labelW+12,cellW=cellW,barW=cellW*10+18}
end
function Skills:onMouseWheel(delta)
    self.scrollY=math.max(0,math.min(self.maxScroll or 0,self.scrollY-delta*42))
    return true
end
function Skills:prerender()
    T.write(self,MCP.text("Skills",getText("IGUI_YeseMarket_SkillRestore_ListSkill")),2,3,25,C.text,nil,UIFont.Medium)
    T.write(self,MCP.text("Level",getText("IGUI_MewrenGuild_TableLevel")).."  "..tostring(self.total),self.width-4,6,22,C.action,"right",UIFont.Medium)
    self.hoverSkill=nil
    self:setStencilRect(0,42,self.width,self.height-42)
    for _,card in ipairs(self.cards) do
        local y=card.y-self.scrollY
        if y+card.h>42 and y<self.height then
            T.panel(self,card.x,y,card.w,card.h)
            T.rect(self,card.x,y,3,32,C.action,.70)
            T.write(self,T.fit(card.group.name,card.w-28,UIFont.Medium,22),card.x+14,y+8,22,C.action,nil,UIFont.Medium)
            for i,r in ipairs(card.group.rows) do
                local ry=y+42+(i-1)*card.rowH
                local layout=card.metrics
                local labelW=layout.labelW
                T.write(self,T.fit(r.name,labelW,UIFont.Small,19),card.x+14+labelW,ry+3,19,C.text,"right")
                local bx=card.x+layout.barX
                local cellW=layout.cellW
                for n=1,10 do
                    local px=bx+(n-1)*(cellW+2)
                    T.rect(self,px,ry+6,cellW,15,C.shell)
                    if n<=r.level then T.rect(self,px+1,ry+7,cellW-2,13,C.action,.90)
                    elseif n==r.level+1 and r.progress>0 then
                        T.rect(self,px+1,ry+7,(cellW-2)*r.progress,13,C.endurance,.90)
                    end
                    T.border(self,px,ry+6,cellW,15,C.border,.75)
                end
                T.write(self,tostring(r.level).."/10",bx+layout.barW+10,ry+3,18,C.muted)
                if self:isMouseOver() then
                    local mx,my=self:getMouseX(),self:getMouseY()
                    if mx>=card.x and mx<card.x+card.w and my>=math.max(42,ry) and my<ry+card.rowH then self.hoverSkill=r end
                end
            end
        end
    end
    self:clearStencilRect()
    if self.maxScroll>0 then
        local thumb=math.max(28,(self.height-42)^2/(self.maxBottom-42))
        T.rect(self,self.width-3,42+(self.height-42-thumb)*self.scrollY/self.maxScroll,3,thumb,C.action,.8)
    end
end
function Skills:render()
    local r=self.hoverSkill
    if not r then return end
    local line=r.level>=10 and MCP.text("MaximumLevel",getText("IGUI_WinterHome0844_d6d8e1de4a98"))
        or MCP.text("NextLevelXP",getText("IGUI_WinterHome0844_6ce190a122f9")).."  "..string.format("%.0f / %.0f",math.max(0,r.xp-r.base),math.max(0,r.goal-r.base))
    local width=math.min(self.width-12,math.max(T.measure(line,UIFont.Small,18),T.measure(r.name,UIFont.Small,21))+28)
    local x=math.max(4,math.min(self:getMouseX()+16,self.width-width-4))
    local y=math.max(42,math.min(self:getMouseY()+22,self.height-76))
    T.frame(self,x,y,width,72)
    T.write(self,r.name,x+14,y+10,21,C.action)
    T.write(self,line,x+14,y+40,18,C.text)
end

local Traits=ISPanel:derive("MCPTraitIcons")
Pages.Traits=Traits
function Traits:new(x,y,w,h)
    local o=ISPanel.new(self,x,y,w,h)
    o.background=false;o.rows={};o.hits={};o.scrollY=0;o.detailScroll=0
    return o
end
function Traits:refresh(player)
    self.rows=P.traits(player)
    local found=false
    for _,r in ipairs(self.rows) do if r.id==self.selectedId then found=true end end
    if not found then
        self.selectedId=self.rows[1] and self.rows[1].id
        self.detailScroll=0
    end
end
function Traits:selected()
    for _,r in ipairs(self.rows) do if r.id==self.selectedId then return r end end
end
function Traits:prerender()
    self.hits={};self.detailMax=0
    local detailW=math.floor(self.width*.40)
    local gridW=self.width-detailW-14
    local detailX=gridW+14
    T.panel(self,0,0,gridW,self.height)
    T.panel(self,detailX,0,detailW,self.height)
    T.write(self,MCP.text("AllTraits",getText("IGUI_WinterHome0844_f115607c04f5")),18,17,23,C.text,nil,UIFont.Medium)
    T.write(self,tostring(#self.rows),gridW-18,19,21,C.muted,"right")
    T.rect(self,18,49,gridW-36,1,C.border,.65)
    local size,pitch=56,72
    local columns=math.max(1,math.floor((gridW-30)/pitch))
    local margin=math.floor((gridW-columns*pitch+pitch-size)/2)
    local contentY=66
    local contentHeight=contentY+math.ceil(#self.rows/columns)*pitch+8
    self.maxScroll=math.max(0,contentHeight-self.height)
    self.scrollY=math.max(0,math.min(self.scrollY,self.maxScroll))
    self:setStencilRect(1,55,gridW-2,self.height-56)
    for i,r in ipairs(self.rows) do
        local x=margin+((i-1)%columns)*pitch
        local y=contentY+math.floor((i-1)/columns)*pitch-self.scrollY
        if y+size>55 and y<self.height then
            local hover=self:isMouseOver() and self:getMouseX()>=x and self:getMouseX()<x+size
                and self:getMouseY()>=math.max(55,y) and self:getMouseY()<y+size
            T.rect(self,x,y,size,size,r.id==self.selectedId and C.selection or C.shell)
            T.border(self,x,y,size,size,(hover or r.id==self.selectedId) and C.action or C.border,.85)
            if r.texture then self:drawTextureScaled(r.texture,x+10,y+10,size-20,size-20,1,1,1,1)
            else T.write(self,"?",x+size/2,y+8,34,C.muted,"center") end
            self.hits[#self.hits+1]={x=x,y=y,w=size,h=size,row=r}
        end
    end
    self:clearStencilRect()
    if self.maxScroll>0 then
        local track=self.height-64
        local thumb=math.max(24,track*track/(contentHeight-64))
        T.rect(self,gridW-5,56+(track-thumb)*self.scrollY/self.maxScroll,3,thumb,C.action,.8)
    end
    if #self.rows==0 then T.write(self,MCP.text("NoTraits",getText("IGUI_WinterHome0844_af71a58ee043")),gridW/2,95,22,C.muted,"center") end
    local r=self:selected()
    if r then
        if r.texture then self:drawTextureScaled(r.texture,detailX+22,24,44,44,1,1,1,1) end
        local nameX=detailX+(r.texture and 80 or 22)
        local nameLines=T.wrap(r.name,detailX+detailW-22-nameX,25,UIFont.Medium)
        for i,line in ipairs(nameLines) do T.write(self,line,nameX,28+(i-1)*30,25,C.text,nil,UIFont.Medium) end
        local y=math.max(88,38+#nameLines*30)
        T.rect(self,detailX+22,y,detailW-44,1,C.border,.65)
        local lines=T.wrap(r.description,detailW-44,20,UIFont.Small)
        local available=math.max(1,math.floor((self.height-y-38)/28))
        local start=math.min(self.detailScroll or 0,math.max(0,#lines-available))
        self.detailMax=math.max(0,#lines-available)
        for i=1,available do
            if lines[i+start] then T.write(self,lines[i+start],detailX+22,y+22+(i-1)*28,20,C.text) end
        end
    end
    self.detailX=detailX
end
function Traits:render()
    if not self:isMouseOver() then return end
    local x,y=self:getMouseX(),self:getMouseY()
    for _,hit in ipairs(self.hits) do
        if x>=hit.x and x<hit.x+hit.w and y>=math.max(55,hit.y) and y<hit.y+hit.h then
            local width=T.measure(hit.row.name,UIFont.Small,20)+24
            width=math.min(self.width-8,width)
            local px=math.max(4,math.min(x+16,self.width-width-4))
            local py=math.max(4,math.min(y+20,self.height-44))
            T.frame(self,px,py,width,40)
            T.write(self,T.fit(hit.row.name,width-24,UIFont.Small,20),px+12,py+9,20,C.text)
        end
    end
end
function Traits:onMouseDown(x,y) return true end
function Traits:onMouseUp(x,y)
    for _,hit in ipairs(self.hits) do
        if x>=hit.x and x<hit.x+hit.w and y>=math.max(55,hit.y) and y<hit.y+hit.h then
            self.selectedId=hit.row.id;self.detailScroll=0;return true
        end
    end
    return true
end
function Traits:onMouseWheel(delta)
    if self:getMouseX()>=(self.detailX or self.width) then
        self.detailScroll=math.max(0,math.min(self.detailMax or 0,(self.detailScroll or 0)-delta*2))
    else self.scrollY=math.max(0,math.min(self.maxScroll or 0,self.scrollY-delta*48)) end
    return true
end
local Protection=ISPanel:derive('MCPProtection')
Pages.Protection=Protection
function Protection:new(x,y,w,h)
 local o=ISPanel.new(self,x,y,w,h);o.rows={};o.background=false;o.scrollY=0;return o
end
function Protection:refresh(player)
 self.rows={}
 if player and player._mcpProfile then self.rows=player._mcpProfile.protection or {};return end
 if player and BodyPartType and BodyPartType.MAX then
  for i=0,BodyPartType.ToIndex(BodyPartType.MAX)-1 do
   self.rows[#self.rows+1]={index=i,scratch=player:getBodyPartClothingDefense(i,false,false),bite=player:getBodyPartClothingDefense(i,true,false),bullet=player:getBodyPartClothingDefense(i,false,true)}
  end
 end
end
function Protection:onMouseWheel(delta)
 self.scrollY=math.max(0,math.min(math.max(0,#self.rows*32-self.height+64),self.scrollY-delta*32));return true
end
function Protection:prerender()
 T.panel(self,0,0,self.width,self.height)
 T.write(self,getText('IGUI_WH_protectionColumns'),20,16,22,C.action)
 self:setStencilRect(0,55,self.width,self.height-55)
 for i,row in ipairs(self.rows) do
  local y=58+(i-1)*32-self.scrollY
  if y+32>=55 and y<self.height then
   local part=BodyPartType.FromIndex(row.index)
   local name=BodyPartType.getDisplayName and BodyPartType.getDisplayName(part) or tostring(part)
   T.write(self,name,22,y,19,C.text)
   T.write(self,string.format('%.1f%% / %.1f%% / %.1f%%',row.scratch or 0,row.bite or 0,row.bullet or 0),self.width-24,y,19,C.text,'right')
  end
 end
 self:clearStencilRect()
end
return Pages
