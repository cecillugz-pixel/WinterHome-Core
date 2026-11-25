-- Character skills: readable three-lane black-metal skill ledger (UI only).
-- Live PZ perks, book multipliers, native tooltip and literature entry unchanged.
require "ISUI/ISPanel"
require "ISUI/ISButton"
local Native=require "MewrenCharacterPanel/MCP_NativeUI"
local MCP=require "MewrenCharacterPanel/MCP_Core"
local P=require "MewrenCharacterPanel/MCP_Profile"
local T=require "MewrenCharacterPanel/MCP_Theme"
local C=T.colors
local Pages={}
MCP.ProfilePages=Pages

-- All overlay colors include alpha: T.write calls the native Java DrawText overload.
local S={
    card={r=.105,g=.103,b=.100,a=1},
    header={r=.19,g=.177,b=.151,a=1},
    row={r=.20,g=.184,b=.155,a=1},
    hover={r=.29,g=.251,b=.191,a=1},
    dark={r=.073,g=.070,b=.066,a=1},
    darkInset={r=.12,g=.115,b=.105,a=1},
    gold={r=.94,g=.75,b=.45,a=1},
    paleGold={r=1.00,g=.86,b=.63,a=1},
    ivory={r=.96,g=.92,b=.85,a=1},
    mint={r=.67,g=.88,b=.65,a=1},
    study={r=.96,g=.76,b=.41,a=1},
}
local TOP_H=46
local CELL_GAP=2
local SKILL_NAME_SIZE=23 -- fixed: 15% larger than the previous 20px rows

local Skills=ISPanel:derive("MCPSkillCards")
Pages.Skills=Skills
function Skills:new(x,y,w,h)
    local o=ISPanel.new(self,x,y,w,h)
    o.background=false
    o.groups={};o.cards={};o.scrollY=0;o.total=0
    o.previousLevels=nil;o.recentLevels={};o.lastSubject=nil
    o.listBottom=h
    return o
end
function Skills:createChildren()
    ISPanel.createChildren(self)
    self.training=ISButton:new(0,0,124,32,getText('IGUI_LiteratureUI_Title'),self,function(page)Native.openLiterature(page)end)
    self.training:initialise();self.training:instantiate();self:addChild(self.training)
    T.button(self.training,getText('IGUI_LiteratureUI_Title'),false,true)
end
function Skills:hideTooltip() Native.hideTooltip(self) end
function Skills:setVisible(visible)
    ISPanel.setVisible(self,visible)
    if not visible then self:hideTooltip() end
end
function Skills:refresh(player)
    self:hideTooltip()
    self.subject=player
    if self.training then self.training:setVisible(player~=nil and player._mcpProfile==nil) end
    local groups,total=P.skills(player)
    -- Full rebuild only when entering the page or changing the subject.
    if self.lastSubject~=player then
        self.previousLevels=nil;self.recentLevels={};self.lastSubject=player
    end
    local levels={};self.rowsById={}
    local now=getTimestampMs()
    for _,group in ipairs(groups) do
        for _,row in ipairs(group.rows) do
            local key=tostring(group.id)..":"..tostring(row.id)
            levels[key]=row.level
            self.rowsById[row.id]={row=row,key=key}
            if self.previousLevels and self.previousLevels[key]~=nil
                and row.level>self.previousLevels[key] and not (player and player._mcpProfile) then
                self.recentLevels[key]=now+4700
            end
        end
    end
    self.previousLevels=levels
    self.groups,self.total=groups,total
    self:layoutCards()
end
function Skills:refreshChanged(dirty)
    local player=self.subject
    if not player or not self.rowsById then return self:refresh(player) end
    -- Unknown event IDs use the normal page refresh; known perks update in place.
    for id in pairs(dirty) do
        if not self.rowsById[id] then return self:refresh(player) end
    end
    local now=getTimestampMs()
    for id in pairs(dirty) do
        local entry=self.rowsById[id];local row=entry.row
        local old=row.level
        P.readSkill(player,row)
        self.total=self.total+row.level-old
        self.previousLevels[entry.key]=row.level
        if row.level>old then self.recentLevels[entry.key]=now+4700 end
    end
end
-- Preserve native group IDs and the existing stable three-column ordering.
local skillPlacement={
    combat={1,1},melee={1,1},firearm={1,2},crafting={2,1},
    physicalcategory={3,1},survivalist={3,2},farmingcategory={2,2},
}
function Skills:layoutCards()
    -- All native groups fit one screen at the standard 3-column viewport.
    -- Agriculture follows Crafting in lane 2, freeing the tall right lane.
    local columns=self.width>=1120 and 3 or 2
    local gap=14
    local pad=self.height<620 and 10 or 13
    local cardW=math.floor((self.width-gap*(columns-1))/columns)
    local desiredRowH=self.height<620 and 34 or self.height<760 and 39 or 44
    self.listBottom=self.height -- no footer legend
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
    local plans,counts,rows,load={},{},{},{}
    for i=1,columns do counts[i]=0;rows[i]=0;load[i]=0 end
    local function assign(group,column)
        plans[#plans+1]={group=group,column=column}
        counts[column]=counts[column]+1
        rows[column]=rows[column]+#group.rows
        load[column]=load[column]+44+pad+#group.rows*desiredRowH+gap
    end
    for _,item in ipairs(ordered) do
        if item.column<=columns then assign(item.group,item.column)
        else
            local shortest=1
            for col=2,columns do if load[col]<load[shortest] then shortest=col end end
            assign(item.group,shortest)
        end
    end
    -- Non-native modded categories use the shortest lane, never discarded.
    for _,group in ipairs(extra) do
        local shortest=1
        for col=2,columns do if load[col]<load[shortest] then shortest=col end end
        assign(group,shortest)
    end
    local rowH=desiredRowH
    for col=1,columns do
        if rows[col]>0 then
            local fixed=TOP_H+4+counts[col]*(44+pad)+math.max(0,counts[col]-1)*gap
            rowH=math.min(rowH,math.floor((self.height-8-fixed)/rows[col]))
        end
    end
    rowH=math.max(26,rowH)
    local bottoms={}
    for col=1,columns do bottoms[col]=TOP_H+4 end
    self.cards={};self.maxBottom=TOP_H
    for _,item in ipairs(plans) do
        local group,col=item.group,item.column
        local height=44+#group.rows*rowH+pad
        local card={x=(col-1)*(cardW+gap),y=bottoms[col],
            w=cardW,h=height,group=group,rowH=rowH}
        card.metrics=Skills.rowLayout(card)
        self.cards[#self.cards+1]=card
        bottoms[col]=bottoms[col]+height+gap
        self.maxBottom=math.max(self.maxBottom,bottoms[col]-gap)
    end
    -- Normally zero; only genuinely undersized windows or unusually many
    -- third-party skill categories may need this safety fallback.
    self.maxScroll=math.max(0,self.maxBottom-self.height+8)
    self.scrollY=math.max(0,math.min(self.scrollY,self.maxScroll))
end
function Skills.rowLayout(card)
    -- Allocate from the actual card width: no fixed 14px cap or 104px label
    -- bottleneck. Keep an independent 22px study badge beside the name.
    local inset=13
    local nameW=math.min(math.floor(card.w*.30),146)
    nameW=math.max(76,nameW)
    local badgeW=22
    local digitW=49
    local nameGap,studyGap,levelGap=7,9,10
    local badgeX=inset+nameW+nameGap
    local barX=badgeX+badgeW+studyGap
    local levelRight=card.w-inset
    local barAvailable=levelRight-digitW-levelGap-barX
    local cellW=math.max(5,math.floor((barAvailable-9*CELL_GAP)/10))
    -- Remaining space stays between last cell and the right-aligned level.
    local barW=10*cellW+9*CELL_GAP
    return {
        inset=inset,nameW=nameW,badgeX=badgeX,badgeW=badgeW,
        barX=barX,cellW=cellW,barW=barW,
        digitW=digitW,levelRight=levelRight,
    }
end
function Skills:onMouseWheel(delta)
    self:hideTooltip()
    self.scrollY=math.max(0,math.min(self.maxScroll or 0,self.scrollY-delta*48))
    return true
end
-- Pixel-only artwork. Unlike font glyphs and subpixel triangles, this reliably
-- renders through the same ISPanel drawRect calls already used in the UI.
local function studyBadge(ui,x,y,size)
    T.rect(ui,x,y,size,size,S.dark,.94)
    T.border(ui,x,y,size,size,S.gold,.44)
    local cx=x+math.floor(size/2)
    local cy=y+math.floor(size/2)
    T.rect(ui,cx-1,cy-1,3,7,S.study,.95)
    T.rect(ui,cx-5,cy-1,3,2,S.study,.95)
    T.rect(ui,cx+3,cy-1,3,2,S.study,.95)
    T.rect(ui,cx-3,cy-3,3,2,S.study,.95)
    T.rect(ui,cx+1,cy-3,3,2,S.study,.95)
    T.rect(ui,cx-1,cy-5,3,2,S.paleGold,.98)
end
function Skills:prerender()
    local h=self.listBottom or self.height
    -- The centered literature button and existing total-level value stay put.
    T.rect(self,0,0,self.width,TOP_H-5,S.header,.35)
    T.rect(self,0,TOP_H-6,self.width,1,C.border,.48)
    T.write(self,MCP.text("Skills",getText("IGUI_YeseMarket_SkillRestore_ListSkill")),10,6,25,C.text,nil,UIFont.Medium)
    T.write(self,MCP.text("Level",getText("IGUI_MewrenGuild_TableLevel")).."  "..tostring(self.total),
        self.width-10,9,22,C.action,"right",UIFont.Medium)
    if self.training then
        self.training:setX(math.floor((self.width-self.training.width)/2))
        self.training:setY(2)
    end
    self.hoverSkill=nil
    local mouseOver=self:isMouseOver()
    local mx,my=0,0
    if mouseOver then mx,my=self:getMouseX(),self:getMouseY() end
    local now=getTimestampMs()
    self:setStencilRect(0,TOP_H,self.width,math.max(1,h-TOP_H))
    for _,card in ipairs(self.cards) do
        local y=card.y-self.scrollY
        if y+card.h>TOP_H and y<h then
            -- A three-tone inner header, metallic hairline and muted lower body.
            T.rect(self,card.x,y,card.w,card.h,S.card,.96)
            T.border(self,card.x,y,card.w,card.h,C.border,.49)
            T.rect(self,card.x+1,y+1,card.w-2,39,S.header,.67)
            T.rect(self,card.x+1,y+1,3,37,S.gold,.64)
            T.rect(self,card.x+12,y+39,card.w-24,2,C.border,.48)
            T.rect(self,card.x+12,y+40,card.w-24,1,S.gold,.23)
            T.write(self,T.fit(card.group.name,card.w-34,UIFont.Medium,23),
                card.x+17,y+7,23,S.ivory,nil,UIFont.Medium)
            for i,r in ipairs(card.group.rows) do
                local ry=y+44+(i-1)*card.rowH
                local layout=card.metrics
                local rowMid=ry+math.floor(card.rowH/2)
                local cellY=rowMid-9
                local textY=rowMid-12
                local key=tostring(card.group.id)..":"..tostring(r.id)
                local levelUp=(self.recentLevels[key] or 0)>now
                local over=mouseOver and mx>=card.x and mx<card.x+card.w
                    and my>=math.max(TOP_H,ry) and my<math.min(h,ry+card.rowH)
                if i%2==1 then T.rect(self,card.x+2,ry,card.w-4,card.rowH,S.row,.105) end
                if levelUp then
                    T.rect(self,card.x+2,ry+1,card.w-4,card.rowH-2,S.mint,.115)
                    T.rect(self,card.x+3,ry+5,2,card.rowH-10,S.mint,.72)
                elseif over then
                    T.rect(self,card.x+2,ry+1,card.w-4,card.rowH-2,S.hover,.32)
                    T.rect(self,card.x+3,ry+5,2,card.rowH-10,S.gold,.57)
                end
                local lineX=card.x+13
                T.write(self,T.fit(r.name,layout.nameW-3,UIFont.Small,SKILL_NAME_SIZE),
                    lineX, textY,SKILL_NAME_SIZE,levelUp and S.mint or S.ivory)
                -- Book multiplier is separate from profession/trait XP boosts.
                local xp=self.subject and self.subject:getXp()
                local multiplier=xp and xp:getMultiplier(r.perk:getType()) or 0
                if multiplier>0 and r.level<10 then
                    studyBadge(self,card.x+layout.badgeX,rowMid-11,layout.badgeW)
                end
                local bx=card.x+layout.barX
                local cellW=layout.cellW
                local fillColor=levelUp and S.mint or S.gold
                for n=1,10 do
                    local px=bx+(n-1)*(cellW+CELL_GAP)
                    T.rect(self,px,cellY,cellW,18,S.dark,.95)
                    if n<=r.level then
                        T.rect(self,px+1,cellY+1,cellW-2,16,fillColor,.84)
                        T.rect(self,px+2,cellY+2,cellW-4,2,S.paleGold,levelUp and .15 or .32)
                        T.rect(self,px+1,cellY+15,cellW-2,2,S.darkInset,.25)
                    elseif n==r.level+1 and r.progress>0 then
                        local prog=math.max(1,math.floor((cellW-2)*r.progress+.5))
                        T.rect(self,px+1,cellY+1,prog,16,S.ivory,.92)
                        T.rect(self,px+1,cellY+1,prog,2,S.paleGold,.30)
                    end
                    T.border(self,px,cellY,cellW,18,C.border,.62)
                end
                T.write(self,tostring(r.level).."/10",
                    card.x+layout.levelRight,textY-1,21,levelUp and S.mint or S.ivory,
                    "right",UIFont.Medium)
                T.rect(self,card.x+13,ry+card.rowH-1,card.w-26,1,C.border,.27)
                if over then
                    local index=mx>=bx and math.floor((mx-bx)/(cellW+CELL_GAP))
                        or math.max(0,r.level-1)
                    self.hoverSkill={
                        row=r,index=math.max(0,math.min(9,index)),y=ry+card.rowH,
                    }
                end
            end
        end
    end
    self:clearStencilRect()
    if self.maxScroll>0 then
        local viewport=math.max(1,h-TOP_H)
        local content=math.max(viewport,self.maxBottom-TOP_H+8)
        local thumb=math.max(27,viewport*viewport/content)
        thumb=math.min(thumb,viewport)
        T.rect(self,self.width-4,TOP_H+(viewport-thumb)*self.scrollY/self.maxScroll,
            3,thumb,C.action,.76)
    end
end
function Skills:render()
    local hover=self.hoverSkill
    if not hover or not self:isMouseOver() then self:hideTooltip();return end
    local message=Native.skillMessage(self.subject,hover.row.perk,hover.index)
    if not message then self:hideTooltip();return end
    Native.showTooltip(self,nil,message,self:getAbsoluteX()+self:getMouseX()+12,self:getAbsoluteY()+hover.y+8)
end
function Skills:onMouseMoveOutside()self:hideTooltip()end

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
return Pages
