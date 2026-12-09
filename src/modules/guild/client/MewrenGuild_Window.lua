-- Guild front end; existing commands and authoritative business data retained.
if isServer() and not isClient() then return end
require 'MewrenGuild_Shared'
require 'MewrenGuild_Client'
require 'ISUI/ISPanel'
require 'ISUI/ISButton'
require 'ISUI/ISContextMenu'
local Honor=require 'WinterHome/WH_HonorClient'
require 'ISUI/ISTextEntryBox'
require 'MewrenGuild_UITheme'
local G, C = MewrenGuild, MewrenGuildClient
local T = G.UITheme
local P = T.Colors
local L = require 'MewrenGuild_UILayout'
MewrenGuildWindow = ISPanel:derive('MewrenGuildWindow')
local W = MewrenGuildWindow
local function tr(k) return G.tr('IGUI_MewrenGuild_'..k) end
local function number(n)
    local value=tostring(math.floor(tonumber(n) or 0))
    local grouped=value:reverse():gsub('(%d%d%d)','%1,'):reverse():gsub('^,',''):gsub('^-,','-')
    return grouped
end
local function mine() return C.data and C.data.mine end
local function data() return C.data or {} end
local function color(style)
    return style=='gold' and P.Action or style=='dim' and P.TextMuted
        or style=='weak' and P.TextWeak or style=='success' and P.Success or P.Text
end
local function chars(value)
    local out, s, i = {}, tostring(value or ''), 1
    while i<=#s do
        local b=s:byte(i);local n=b>=240 and 4 or b>=224 and 3 or b>=192 and 2 or 1
        out[#out+1]=s:sub(i,i+n-1);i=i+n
    end
    return out
end
local function measure(s, size, font)
    return getTextManager():MeasureStringX(font or UIFont.Small,tostring(s))*T.TextZoom(font or UIFont.Small,size or 18)
end
local function fit(s, width, size, font)
    s=tostring(s or '');width=math.max(0,width or 0)
    if measure(s,size,font)<=width then return s end
    local out='';local dots='...'
    if measure(dots,size,font)>width then return '' end
    for _,c in ipairs(chars(s)) do
        if measure(out..c..dots,size,font)>width then break end
        out=out..c
    end
    return out..dots
end
local function write(ui,s,x,y,style,size,width,align,font)
    size=size or 18;font=font or UIFont.Small
    if width then s=fit(s,width,size,font) end
    T.Write(ui,tostring(s or ''),x,y,font,color(style),size,align)
end
local function lines(s,width,limit,size)
    local out={};size=size or 18
    for part in (tostring(s or '')..'\n'):gmatch('(.-)\n') do
        local line=''
        for _,c in ipairs(chars(part)) do
            if line~='' and measure(line..c,size)>width then
                out[#out+1]=line;line=c
                if #out>=limit then out[limit]=fit(out[limit]..'...',width,size);return out end
            else line=line..c end
        end
        out[#out+1]=line
        if #out>=limit then return out end
    end
    return out
end
local function paragraph(ui,s,x,y,width,limit,style,size)
    size=size or 18
    for i,line in ipairs(lines(s,width,limit,size)) do write(ui,line,x,y+(i-1)*(size+5),style,size,width) end
end
local function fill(ui,x,y,w,h,c,a)
    if w>0 and h>0 then ui:drawRect(x,y,w,h,a or c.a or 1,c.r,c.g,c.b) end
end
local function panel(ui,r)
    T.DrawTexture(ui,'Surface_Panel',r.x,r.y,r.w,r.h)
end
local function card(ui,x,y,w,h)
    T.DrawRoundedSurface(ui,x,y,w,h,{fill=P.Panel,border=P.BorderSoft,borderAlpha=.68})
end
local function divider(ui,x,y,w)
    fill(ui,x,y,w,1,P.BorderSoft,.65)
end
local function bar(ui,x,y,w,ratio,height)
    height=height or 10
    fill(ui,x,y,w,height,P.ControlFill)
    fill(ui,x,y,math.floor(w*math.max(0,math.min(1,ratio or 0))),height,P.Action)
end

local function hovered(b) return b.mouseOver==true and b:isMouseOver() end
local artCache={}
local function art(name)
    if artCache[name]==nil and getTexture then artCache[name]=getTexture('media/textures/MewrenGuild/Presentation/'..name..'.png') end
    return artCache[name]
end
local function icon(ui,name,x,y,size,c)
    local texture=art(name);c=c or P.Action
    if texture then ui:drawTextureScaled(texture,x,y,size,size,c.a or 1,c.r,c.g,c.b) end
end
local function illustration(ui,name,x,y,w,h)
    local texture=art(name)
    if texture then
        local scale=math.min(w/texture:getWidth(),h/texture:getHeight())
        local iw,ih=texture:getWidth()*scale,texture:getHeight()*scale
        ui:drawTextureScaled(texture,x+(w-iw)/2,y+(h-ih)/2,iw,ih,1,1,1,1)
    end
end
local function section(ui,r,title,glyph,right)
    panel(ui,r)
    fill(ui,r.x+1,r.y+1,r.w-2,36,P.Panel,.72)
    divider(ui,r.x+1,r.y+37,r.w-2)
    if glyph then icon(ui,glyph,r.x+14,r.y+9,20,P.TextMuted) end
    local rightW=right and math.min(r.w*.48,measure(right,18)) or 0
    write(ui,title,r.x+(glyph and 44 or 16),r.y+8,'light',20,r.w-64-(right and rightW+20 or 0))
    if right then write(ui,right,r.x+r.w-16,r.y+9,'dim',18,rightW,'right') end
end
local function tagValue(value) return G.trim(tostring(value or '')) end
local function badge(ui,value,x,y,width,height,c,size,padding)
    c=c or P.Action;size=size or 15;padding=padding or 12
    fill(ui,x,y,width,height,P.Selection)
    ui:drawRectBorder(x,y,width,height,.75,c.r,c.g,c.b)
    T.Write(ui,fit(value,width-padding,size),x+width/2,y+(height-size)/2,UIFont.Small,c,size,'center')
end
local function roleIcon(rank) return rank=='owner' and 'crown' or rank=='officer' and 'shield' or 'members' end
local function rankName(rank) return tr(rank=='owner' and 'RoleOwner' or rank=='officer' and 'RoleOfficer' or 'RoleMember') end
local function bonusValue(rep) return number(G.bonus(rep))..string.char(37) end
local function itemTexture(item)
    local currency=G.SHOP_CURRENCIES[item.type]
    if currency then return getTexture and getTexture(currency.texture) or nil end
    if getScriptManager then
        local ok,texture=pcall(function()
            local script=getScriptManager():FindItem(item.type)
            return script and script.getNormalTexture and script:getNormalTexture()
        end)
        if ok and texture then return texture end
    end
    return getTexture and getTexture('Item_'..item.type:gsub('^Base%.','')) or nil
end
local function productIcon(ui,item,x,y,size)
    local texture=itemTexture(item)
    if texture then ui:drawTextureScaled(texture,x,y,size,size,1,1,1,1)
    else icon(ui,(item.id=='bandage' or item.id=='pills') and 'medical' or 'supplies',x,y,size,P.TextMuted) end
end
local function itemName(item)
    local currency=G.SHOP_CURRENCIES[item.type]
    if currency then return G.tr(currency.name) end
    if getScriptManager then
        local ok,name=pcall(function()
            local script=getScriptManager():FindItem(item.type)
            return script and script:getDisplayName()
        end)
        if ok and name and name~='' then return name end
    end
    return item.type
end
local function findText(row,query)
    return query=='' or tostring(row.name or ''):lower():find(query,1,true)~=nil
end


-- Same button painter, text zoom and states as Trading Station FoundationButton.
local Button=ISButton:derive('MewrenGuildTemplateButton')
function Button:new(x,y,w,h,title,target,callback)
    local o=ISButton.new(self,x,y,w,h,title or '',target,callback)
    o.background=false;o.displayBackground=false;o.border=false;o.isBorderVisible=false
    o.font=UIFont.Small;o.fontSize=20
    return o
end
function Button:prerender()
    if not self.guildClose then T.DrawButton(self) end
    if self.updateTooltip then self:updateTooltip() end
end
function Button:render()
    if self.guildClose then return end
    if self.rowPainter then self.rowPainter(self);return end
    local c=T.ButtonTextColor(self)
    c=T.CopyColor(c,self.enable~=false and 1 or .42)
    local size=math.min(self.fontSize or 18,self.height-8)
    if self.glyph then
        local glyphSize=self.mainGlyph and 20 or 24
        local left=12+glyphSize+10
        icon(self,self.glyph,12,(self.height-glyphSize)/2,glyphSize,c)
        local reserve=self.countBadge and 37 or 8
        T.Write(self,fit(self.title,self.width-left-reserve,size,self.font),left,(self.height-size)/2,self.font,c,size)
        if self.countBadge then badge(self,self.countBadge,self.width-34,(self.height-23)/2,25,23,nil,13,4) end
    else
        local value=fit(self.title,self.width-16,size,self.font)
        T.Write(self,value,self.width/2,(self.height-size)/2,self.font,c,size,'center')
    end
end
local Entry=ISTextEntryBox:derive('MewrenGuildTemplateEntry')
function Entry:new(x,y,w,h)
    local o=ISTextEntryBox.new(self,'',x,y,w,h)
    o.font=UIFont.Small;o.backgroundColor=T.CopyColor(P.ControlFill);o.borderColor=T.CopyColor(P.BorderSoft)
    o.textColor=T.CopyColor(P.Text);o.fontColor=T.CopyColor(P.Text)
    return o
end
function Entry:instantiate()
    ISTextEntryBox.instantiate(self)
    if self.setHasFrame then self:setHasFrame(false) end
    if self.setTextRGBA then self:setTextRGBA(P.Text.r,P.Text.g,P.Text.b,1) end
end
function Entry:prerender()
    local focus=self.javaObject and self:isFocused()
    local hover=hovered(self)
    T.DrawRoundedSurface(self,0,0,self.width,self.height,{fill=(focus or hover) and P.ControlFillHover or P.ControlFill,
        border=focus and P.ControlBorderFocus or hover and P.Border or P.BorderSoft})
    local bg,border=self.backgroundColor,self.borderColor
    self.backgroundColor={r=0,g=0,b=0,a=0};self.borderColor={r=0,g=0,b=0,a=0}
    ISTextEntryBox.prerender(self)
    self.backgroundColor,self.borderColor=bg,border
end
function Entry:render()
    if ISTextEntryBox.render then ISTextEntryBox.render(self) end
    local focused=self.javaObject and self.isFocused and self:isFocused()
    if self.hint and tagValue(self:getInternalText())=='' and not focused then
        T.Write(self,fit(self.hint,self.width-14,17),7,self.height>50 and 7 or (self.height-17)/2,UIFont.Small,P.TextWeak,17)
    end
end
local PaymentDialog=ISPanel:derive('MewrenGuildPaymentDialog')
function PaymentDialog:new(window,command,value,cost)
    local o=ISPanel.new(self,0,0,window.width,window.height)
    o.guildWindow=window;o.command=command;o.value=value;o.cost=cost
    o.background=false;o.border=false;o.moveWithMouse=false
    return o
end
function PaymentDialog:createChildren()
    ISPanel.createChildren(self)
    local x,y=math.floor((self.width-500)/2),math.floor((self.height-254)/2)
    self.cancel=Button:new(x+24,y+194,210,38,tr('Cancel'),self,function(s)s:close()end)
    self.confirm=Button:new(x+266,y+194,210,38,tr('ConfirmPayment'),self,function(s)
        local window=s.guildWindow
        local command,value,cost=s.command,s.value,s.cost
        s:close()
        window:send(command,command=='rename' and {name=value,expectedCost=cost} or {tag=value,expectedCost=cost})
    end)
    self.confirm.accent=true
    for _,button in ipairs({self.cancel,self.confirm}) do
        button:initialise();button:instantiate();self:addChild(button)
    end
end
function PaymentDialog:prerender()
    fill(self,0,0,self.width,self.height,{r=0,g=0,b=0,a=.73})
    local x,y=math.floor((self.width-500)/2),math.floor((self.height-254)/2)
    card(self,x,y,500,254)
    fill(self,x+1,y+1,498,3,P.Action)
    write(self,tr(self.command=='rename' and 'ConfirmRenameTitle' or 'ConfirmTagTitle'),x+24,y+20,'gold',24,452)
    write(self,tr('PaymentTarget')..self.value,x+24,y+65,'light',18,452)
    write(self,tr('PaymentFee')..number(self.cost)..' '..tr('CurrencyName'),x+24,y+104,'gold',21,452)
    write(self,tr('Balance')..number(data().wallet or 0),x+24,y+141,'dim',18,452)
end
function PaymentDialog:close()
    self:setVisible(false)
    if self.guildWindow then
        if self.guildWindow.removeChild then self.guildWindow:removeChild(self) end
        if self.guildWindow._paymentDialog==self then self.guildWindow._paymentDialog=nil end
    end
end
function PaymentDialog:onMouseDown() return true end
function PaymentDialog:onMouseUp() return true end
function W:new(x,y,w,h)
    local o=ISPanel.new(self,x,y,w,h)
    o.background=false;o.border=false;o.moveWithMouse=false
    o.view='home';o.section='people';o.page={browse=1,members=1,people=1,applications=1,shop=1,manifesto=1}
    o.registrations={};o.selection=nil;o._confirm=nil;o.layout=L.Compute(w,h)
    return o
end
function W:close()
    if self._paymentDialog then self._paymentDialog:close() end
    self:clearConfirmation()
    self:setCapture(false);self:setVisible(false);self:removeFromUIManager()
    if C.window==self then C.window=nil end
end
function W:showPayment(command,value)
    local m=mine()
    if not m or m.rank~='owner' then return end
    value=G.trim(value)
    local valid=command=='rename' and G.validCreateName(value) or command=='tag' and G.validCreateTag(value)
    if not valid then C.notice=tr('InvalidPaymentTarget');return end
    local cost=tonumber(data().config and data().config[command=='rename' and 'renameCost' or 'tagCost']) or 0
    if data().wallet==nil and cost>0 or data().wallet~=nil and data().wallet<cost then
        C.notice=tr('InsufficientFundsShort');return
    end
    if self._paymentDialog then self._paymentDialog:close() end
    local dialog=PaymentDialog:new(self,command,value,cost)
    dialog:initialise();dialog:instantiate();self:addChild(dialog)
    self._paymentDialog=dialog
end
function W:add(where,widget)
    self:addChild(widget);self.registrations[#self.registrations+1]={where=where,widget=widget}
    return widget
end
function W:button(where,label,x,y,w,h,callback,nav)
    local b=Button:new(x,y,w,h,label,self,function(target) callback(target) end)
    b:initialise();b:instantiate()
    if nav then b.ymNavId=nav end
    return self:add(where,b)
end
function W:field(where,x,y,w,h)
    local e=Entry:new(x,y,math.max(40,w),h or L.ControlHeight)
    e:initialise();e:instantiate();return self:add(where,e)
end
function W:clearConfirmation()
    if self._confirmNotice and C.notice==self._confirmNotice then C.notice='' end
    self._confirm=nil;self._confirmNotice=nil
end
function W:send(command,args)
    self:clearConfirmation();C.send(command,args or {})
end
function W:goTo(view)
    self:clearConfirmation();self.view=view
    if view~='manage' then self.section='people' end
    if view=='shop' then C.refresh() end
    self:visibleChildren()
end
function W:manage(section)
    self:clearConfirmation();self.view='manage';self.section=section
    if section=='settings' then self._settingsLoaded=false end
    self:visibleChildren()
end
function W:currentRows()
    local m=mine()
    if self.view=='browse' then return self.filteredGuilds or data().guilds or {} end
    if self.view=='manage' and self.section=='applications' then return self.filteredApplications or (m and m.applications) or {} end
    return self.filteredMembers or (m and m.members) or {}
end
function W:updateFilters()
    local m=mine()
    local guildQuery=self.guildSearch and G.trim(self.guildSearch:getInternalText()):lower() or ''
    local guilds=data().guilds
    if self._filterGuilds~=guilds or self._guildQuery~=guildQuery then
        if guildQuery=='' then
            self.filteredGuilds=guilds or {}
        else
            self.filteredGuilds={}
            for _,row in ipairs(guilds or {}) do
                if findText(row,guildQuery) or tostring(row.tag or ''):lower():find(guildQuery,1,true) then
                    self.filteredGuilds[#self.filteredGuilds+1]=row
                end
            end
        end
        if self._guildQuery~=guildQuery then self.page.browse=1 end
        self._guildQuery=guildQuery;self._filterGuilds=guilds
    end
    local memberQuery=self.memberSearch and G.trim(self.memberSearch:getInternalText()):lower() or ''
    local appQuery=self.applicationSearch and G.trim(self.applicationSearch:getInternalText()):lower() or ''
    if self._filterMembers~=(m and m.members) or self._memberQuery~=memberQuery then
        self.filteredMembers={}
        for _,row in ipairs(m and m.members or {}) do if findText(row,memberQuery) then self.filteredMembers[#self.filteredMembers+1]=row end end
        self._memberQuery=memberQuery;self._filterMembers=m and m.members
        self.page.members=1;self.page.people=1
    end
    if self._filterApplications~=(m and m.applications) or self._appQuery~=appQuery then
        self.filteredApplications={}
        for _,row in ipairs(m and m.applications or {}) do
            if findText(row,appQuery) or tostring(row.message or ''):lower():find(appQuery,1,true) then self.filteredApplications[#self.filteredApplications+1]=row end
        end
        self._appQuery=appQuery;self._filterApplications=m and m.applications;self.page.applications=1
    end
end
function W:pageInfo()
    local key,count=nil,0;local size=self.layout.rows
    if self.view=='browse' then key='browse';count=#self:currentRows()
    elseif self.view=='shop' then key='shop';size=4;count=#(data().shop or {})
    elseif self.view=='members' then key='members';count=#self:currentRows();size=math.max(1,math.min(12,math.floor((self.layout.body.h-174)/L.RowHeight)))
    elseif self.view=='manage' and self.section=='people' then key='people';count=#self:currentRows();size=math.max(1,math.min(12,math.floor((self.layout.manage.h-220)/L.RowHeight)))
    elseif self.view=='manage' and self.section=='applications' then key='applications';count=#self:currentRows();size=math.max(1,math.min(12,math.floor((self.layout.manage.h-174)/L.RowHeight)))
    elseif self.view=='manifesto' then
        key='manifesto';self.manifestoLines=lines((mine() and mine().manifesto) or tr('NoManifesto'),self.layout.body.w-48,2048,20)
        size=math.max(1,math.floor((self.layout.body.h-96)/26));count=#self.manifestoLines
    end
    return key,size,count
end
function W:rowIndex(i)
    local key,size=self:pageInfo()
    return (math.max(1,self.page[key or 'members'] or 1)-1)*size+i
end
function W:turnPage(amount)
    local key,size,count=self:pageInfo();if not key then return end
    self.page[key]=math.max(1,math.min(math.max(1,math.ceil(count/size)),(self.page[key] or 1)+amount))
    self:visibleChildren()
end
function W:confirm(command,args)
    local token=command..':'..tostring(args and args.user or '')
    if self._confirm~=token then
        self._confirm=token
        C.notice=tr(command=='transferOwner' and 'TransferConfirm' or command=='disband' and 'DisbandConfirm' or command=='kick' and 'RemoveConfirm' or 'LeaveConfirm')..(args and args.user and ' '..args.user or '')
        self._confirmNotice=C.notice
        return
    end
    self:send(command,args)
end
function W:contributionRecoveryMenu()
    if not Honor.isTitleAdmin() then return end
    local button=self.recoveryButton
    local menu=ISContextMenu.get(0,button:getAbsoluteX(),button:getAbsoluteY()+button:getHeight())
    menu:addOption(tr('RecoveryExport'),nil,function()
        if Honor.isTitleAdmin() then C.send('recoveryExport',{}) end
    end)
    menu:addOption(tr('RecoveryRun'),nil,function()
        if not Honor.isTitleAdmin() then return end
        require 'ISUI/ISModalDialog'
        local dialog=ISModalDialog:new(0,0,440,180,tr('RecoveryConfirm'),true,nil,function(_,clicked)
            if clicked.internal=='YES' and Honor.isTitleAdmin() then C.send('recoveryRun',{confirmed=true}) end
        end)
        dialog:initialise();dialog:addToUIManager()
    end)
end
function W:createChildren()
    ISPanel.createChildren(self)
    local w,h=self.width,self.height
    local a,b,c=self.layout.browseLeft,self.layout.browseRight,self.layout.manage
    local ctrl=L.ControlHeight
    self.closeButton=self:button('all','',w-L.CloseMargin-L.CloseSize,L.CloseMargin,L.CloseSize,L.CloseSize,function(s)s:close()end)
    self.closeButton.guildClose=true
    self.recoveryButton=self:button('all',tr('RecoveryTitle'),w-240,49,160,28,function(window)window:contributionRecoveryMenu()end)
    self.recoveryButton:setVisible(Honor.isTitleAdmin())
    self.mainButtons={}
    for i,row in ipairs({{'home','Home'},{'members','Members'},{'shop','Shop'},{'manage','Manage'}}) do
        local id=row[1]
        local button=self:button('all',tr(row[2]),L.MenuX+(i-1)*(L.MenuWidth+L.MenuGap),L.MenuY,L.MenuWidth,L.MenuHeight,
            function(s)
                if id=='manage' and not(mine() and mine().canManage) then C.notice=tr('NoPermission');return end
                s:goTo(id)
            end,'main_'..id)
        button.font=UIFont.Medium;button.fontSize=23
        self.mainButtons[id]=button
    end
    self.guildSearch=self:field('browse',a.x+48,a.y+52,a.w-66,ctrl)
    self.guildSearch.hint=tr('GuildSearchPlaceholder')
    self.browseRows={}
    for i=1,12 do
        local index=i
        self.browseRows[i]=self:button('browse',tr('Apply'),a.x+a.w-108,a.y+138+(i-1)*L.RowHeight,90,ctrl,
            function(window)
                local row=(window.filteredGuilds or data().guilds or {})[window:rowIndex(index)]
                if row and not row.applied and row.members<row.cap then window:send('apply',{guild=row.name}) end
            end)
    end
    self.newName=self:field('browse',b.x+20,b.y+86,b.w-40,ctrl)
    self.newTag=self:field('browse',b.x+20,b.y+154,b.w-40,ctrl)
    self.newName.hint=tr('NamePlaceholder');self.newTag.hint=tr('TagPlaceholder')
    self.createBtn=self:button('browse',tr('PayCreate'),b.x+20,self.layout.browsePaymentY+114,b.w-40,ctrl,function(window)
        if not C.createInFlight then
            window:send('create',{name=window.newName:getInternalText(),tag=window.newTag:getInternalText()})
        end
    end)
    self.createBtn.accent=true
    local hero,donation=self.layout.homeHero,self.layout.homeDonate
    local donateLayout=L.HomeDonation(donation,false)
    self.donateButton=self:button('home',tr('Donate'),donation.x+18,donateLayout.buttonY,donation.w-36,36,function(s)s:send('donate')end)
    self.donateButton.accent=true
    self.packButtons={};self.packViews={}
    local growth=self.layout.homeGrowth
    local tierW=(growth.w-36)/3
    for i=1,3 do
        local tier=i;local x=growth.x+18+(i-1)*tierW
        self.packButtons[i]=self:button('home',getText('IGUI_WH_tierLocked'),x+tierW*.25,growth.y+growth.h-72,tierW*.5,30,function(window)
            if Honor.packPending then return end
            Honor.packPending=true;window.packRequestedAt=getTimestampMs();Honor.send('pack',{tier=tier})
        end)
        self.packButtons[i].fontSize=18
        self.packViews[i]=self:button('home',getText('IGUI_WH_viewRewards'),x+tierW-104,growth.y+growth.h-112,94,26,function(window)
            local menu=ISContextMenu.get(0,getMouseX(),getMouseY())
            local pack=Honor.packs[tier]
            if not pack or not pack.configured then
                local opt=menu:addOption(getText('IGUI_WH_rewardUnconfigured'),nil,nil);opt.notAvailable=true;return
            end
            for _,item in ipairs(pack.items or {}) do
                local opt=menu:addOption(itemName(item)..' ×'..tostring(item.count),nil,nil);opt.notAvailable=true
            end
        end)
        self.packViews[i].fontSize=16
    end
    self.topup=self:button('all',tr('SoloTopUp'),donation.x+16,donation.y+donation.h-ctrl-10,donation.w-32,ctrl,function(s)s:send('soloGrant')end)
    self.topup.fontSize=18
    if self.layout.compactHome then self.topup:setX(28);self.topup:setY(h-48);self.topup:setWidth(274);self.topup:setHeight(32) end
    self.leaveBtn=self:button('all',tr('Leave'),w-336,h-78,154,32,function(s)s:confirm('leave')end)
    self.disbandBtn=self:button('manage:settings',tr('Disband'),c.x+c.w-160,c.y+370,140,ctrl,function(s)s:confirm('disband')end)
    self.shopButtons={}
    local shop=self.layout.body
    local cellW=math.floor((shop.w-56)/2)
    local cellH=math.floor((shop.h-104)/2)
    self.shopCellW,self.shopCellH=cellW,cellH
    for i=1,4 do
        local index=i
        local x=shop.x+20+((i-1)%2)*(cellW+16)
        local y=shop.y+72+math.floor((i-1)/2)*(cellH+12)
        self.shopButtons[i]=self:button('shop',tr('Buy'),x+14,y+cellH-ctrl-12,cellW-28,ctrl,function(s)
            local item=(data().shop or {})[(s.page.shop-1)*4+index]
            if item then s:send('buy',{id=item.id}) end
        end)
        self.shopButtons[i].accent=true
    end
    self.sectionButtons={}
    for i,row in ipairs({{'people','PeopleManage'},{'applications','Approvals'},{'roles','RoleSettings'},{'settings','GuildSettings'},{'upgrade','Upgrade'}}) do
        local id=row[1]
        local button=self:button('manage',tr(row[2]),37,L.BodyY+8+(i-1)*56,198,53,function(s)s:manage(id)end,'section_'..id)
        button.fontSize=20;button.glyph=({people='members',applications='document',roles='crown',settings='gear',upgrade='growth'})[id];self.sectionButtons[id]=button
    end
    self.memberSearch=self:field('members',self.layout.body.x+48,self.layout.body.y+87,self.layout.body.w-68,ctrl)
    self.manageSearch=self:field('manage:people',c.x+48,c.y+132,c.w-68,ctrl)
    self.applicationSearch=self:field('manage:applications',c.x+48,c.y+87,c.w-68,ctrl)
    self.memberSearch.hint=tr('MemberSearchPlaceholder');self.manageSearch.hint=tr('MemberSearchPlaceholder');self.applicationSearch.hint=tr('ApplicationSearchPlaceholder')
    self.memberOps,self.applicationOps={},{}
    for i=1,12 do
        local index=i
        local y=c.y+209+(i-1)*L.RowHeight+4
        self.memberOps[i]={
            transfer=self:button('manage:people',tr('TransferOwner'),c.x+c.w-374,y,92,32,function(s)
                local r=s:currentRows()[s:rowIndex(index)];local m=mine()
                if r and m and m.rank=='owner' then s:confirm('transferOwner',{user=r.name,expectedOwner=m.owner,confirm=true}) end
            end),
            role=self:button('manage:people',tr('ChangeRank'),c.x+c.w-276,y,158,32,function(s)
                local r=s:currentRows()[s:rowIndex(index)]
                if r then s:send('setRank',{user=r.name,role=r.rank=='officer' and 'member' or 'officer'}) end
            end),
            kick=self:button('manage:people',tr('RemoveMember'),c.x+c.w-108,y,88,32,function(s)
                local r=s:currentRows()[s:rowIndex(index)];if r then s:confirm('kick',{user=r.name}) end
            end)}
        self.applicationOps[i]={
            yes=self:button('manage:applications',tr('Approve'),c.x+c.w-220,c.y+163+(i-1)*L.RowHeight+4,94,32,function(s)
                local r=s:currentRows()[s:rowIndex(index)];if r then s:send('approve',{user=r.name}) end
            end),
            no=self:button('manage:applications',tr('Deny'),c.x+c.w-116,c.y+163+(i-1)*L.RowHeight+4,96,32,function(s)
                local r=s:currentRows()[s:rowIndex(index)];if r then s:send('deny',{user=r.name}) end
            end)}
    end
    self.permControls={}
    local roleLayout=L.RoleCards(c)
    for i,id in ipairs({'officerApprove','officerKick','officerEditManifesto'}) do
        local perm=id
        self.permControls[i]=self:button('manage:roles',tr('Off'),c.x+c.w-166,roleLayout.top+(i-1)*roleLayout.stride+(roleLayout.height-ctrl)/2,130,ctrl,function(s)
            local m=mine();if m then s:send('setRoles',{id=perm,enabled=not(m.roles and m.roles[perm]==true)}) end
        end)
    end
    local settingsLayout=L.Settings(c)
    local fieldX,fieldW=settingsLayout.fieldX,settingsLayout.fieldW
    self.settingsName=self:field('manage:settings',fieldX,c.y+80,fieldW,ctrl)
    self.saveName=self:button('manage:settings',tr('ChangeName'),c.x+c.w-160,c.y+80,140,ctrl,function(s)
        s:showPayment('rename',s.settingsName:getInternalText())end)
    self.settingsTag=self:field('manage:settings',fieldX,c.y+140,fieldW,ctrl)
    self.saveTag=self:button('manage:settings',tr('ChangeTag'),c.x+c.w-160,c.y+140,140,ctrl,function(s)
        s:showPayment('tag',s.settingsTag:getInternalText())end)
    self.rgb={}
    for i=1,3 do self.rgb[i]=self:field('manage:settings',fieldX+(i-1)*78,c.y+200,66,ctrl);self.rgb[i].hint=({'R','G','B'})[i] end
    self.saveRgb=self:button('manage:settings',tr('SaveColor'),c.x+c.w-160,c.y+200,140,ctrl,function(s)
        s:send('tagColor',{r=tonumber(s.rgb[1]:getInternalText()),g=tonumber(s.rgb[2]:getInternalText()),b=tonumber(s.rgb[3]:getInternalText())})end)
    self.settingsManifesto=self:field('manage:settings',c.x+20,settingsLayout.textY,c.w-40,settingsLayout.textH)
    self.settingsManifesto:setMultipleLine(true);self.settingsManifesto.hint=tr('ManifestoPlaceholder')
    self.saveManifesto=self:button('manage:settings',tr('SaveManifesto'),c.x+20,settingsLayout.buttonY,172,ctrl,function(s)
        s:send('manifesto',{text=s.settingsManifesto:getInternalText()})end)
    self.disbandBtn:setY(settingsLayout.buttonY)
    self.previous=self:button('all',tr('Prev'),28,h-78,105,32,function(s)s:turnPage(-1)end)
    self.next=self:button('all',tr('Next'),143,h-78,105,32,function(s)s:turnPage(1)end)
    self.homePane=ISPanel:new(0,L.BodyY,w,h-L.BodyY-44)
    self.homePane:initialise();self.homePane:instantiate();self.homePane.background=false
    self.homePane.prerender=function(pane)
        pane:setStencilRect(0,0,pane.width,pane.height)
        if mine() then self:renderHome(mine(),pane) end
    end
    self.homePane.render=function(pane)pane:clearStencilRect()end
    self.homePane.onMouseWheel=function(_,delta)
        local content=self.layout.homeGrowth.y+self.layout.homeGrowth.h-L.BodyY
        self.homeScroll=math.max(0,math.min(math.max(0,content-self.homePane.height),(self.homeScroll or 0)-delta*36))
        self:positionHomeControls();return true
    end
    self:addChild(self.homePane);self.homeControls={}
    for _,record in ipairs(self.registrations) do
        if record.where=='home' then
            local widget=record.widget;widget.homeBaseY=widget.y
            self:removeChild(widget);self.homePane:addChild(widget);self.homeControls[#self.homeControls+1]=widget
        end
    end
    self:visibleChildren()
end
function W:positionHomeControls()
    for _,widget in ipairs(self.homeControls or {}) do widget:setY(widget.homeBaseY-L.BodyY-(self.homeScroll or 0)) end
end
function W:visibleChildren()
    local m=mine()
    self:updateFilters()
    if (self.view=='home' or self.view=='manifesto') and not m then self.view='browse' end
    if self.view=='browse' and m then self.view='home' end
    if (self.view=='manage' and (not m or not m.canManage)) or ((self.view=='members' or self.view=='shop') and not m) then
        self.view=m and 'home' or 'browse'
    end
    for _,x in ipairs(self.registrations) do
        x.widget:setVisible(x.where=='all' or x.where==self.view or (self.view=='manage' and x.where=='manage:'..self.section))
    end
    self.recoveryButton:setVisible(Honor.isTitleAdmin())
    self.recoveryButton:setEnable(Honor.isTitleAdmin())
    for id,button in pairs(self.mainButtons) do
        button.ymNavActive=id==self.view or (id=='home' and (self.view=='browse' or self.view=='manifesto'))
        button:setEnable(id=='home' or (m~=nil and (id~='manage' or m.canManage==true)))
    end
    for id,button in pairs(self.sectionButtons) do button.ymNavActive=id==self.section end
    self.sectionButtons.applications.countBadge=m and m.permissions and m.permissions.approve and tostring(#(m.applications or {})) or nil
    local key,per,n=self:pageInfo()
    local last=math.max(1,math.ceil(n/per))
    if key then self.page[key]=math.max(1,math.min(last,self.page[key] or 1)) end
    local page=key and self.page[key] or 1
    self.previous:setVisible(key~=nil and not(key=='shop' and n==0));self.previous:setEnable(page>1)
    self.next:setVisible(key~=nil and not(key=='shop' and n==0));self.next:setEnable(page<last)
    local a=self.layout.browseLeft
    if self.view=='browse' then
        self.previous:setX(a.x+18);self.previous:setY(a.y+a.h-48)
        self.next:setX(a.x+133);self.next:setY(a.y+a.h-48)
    else
        self.previous:setX(28);self.previous:setY(self.height-78)
        self.next:setX(143);self.next:setY(self.height-78)
    end
    for i,button in ipairs(self.browseRows) do
        local row=(self.filteredGuilds or data().guilds or {})[self:rowIndex(i)]
        button:setVisible(self.view=='browse' and i<=per and row~=nil)
        button:setEnable(row~=nil and not row.applied and row.members<row.cap and not C.createInFlight)
        button:setTitle(row and row.applied and tr('Applied') or row and row.members>=row.cap and tr('GuildFull') or tr('Apply'))
        button.tooltip=row and row.name or nil
    end
    if m then
        local donation=self.layout.homeDonate
        local d=L.HomeDonation(donation,data().usesSoloWallet==true and not self.layout.compactHome)
        self.donateButton.homeBaseY=d.buttonY
        if not self.layout.compactHome then self.topup:setY(d.topupY) end
        local enough=data().wallet==nil or data().wallet>=(tonumber(data().config and data().config.cost) or 0)
        self.donateButton:setEnable(not m.donationNeedsReview and (m.donationPendingPaid or (not m.dayDonated and enough)))
        self.donateButton:setTitle(m.donationNeedsReview and tr('DonationReviewRequired') or m.donationPendingPaid and tr('ResumePaidDonation') or m.dayDonated and tr('AlreadyDonated') or not enough and tr('InsufficientFundsShort') or tr('Donate'))
        self.donateButton.tooltip=m.donationPendingPaid and tr('ResumePaidDonation') or tr('DonationExplain')
    end
    if Honor.packPending and self.packRequestedAt and getTimestampMs()-self.packRequestedAt>10000 then Honor.packPending=false end
    for i,button in ipairs(self.packButtons) do
        local pack=Honor.packs[i]
        local claimable=pack and pack.unlocked and pack.configured and not pack.claimed and not Honor.packPending
        button:setEnable(claimable==true);button.accent=claimable==true
        button:setTitle(getText(not pack and 'IGUI_WH_rewardUnconfigured' or pack and pack.status=='pending' and 'IGUI_WH_reviewPending' or pack and pack.claimed and 'IGUI_WH_packClaimed' or pack and pack.unlocked and not pack.configured and 'IGUI_WH_rewardUnconfigured' or pack and pack.unlocked and 'IGUI_WH_claim' or 'IGUI_WH_tierLocked'))
        button.tooltip=getText('IGUI_WH_packLimit')
    end
    self.homePane:setVisible(self.view=='home' and m~=nil)
    self:positionHomeControls()
    self.topup:setVisible(self.view=='home' and data().usesSoloWallet==true)
    self.leaveBtn:setVisible((self.view=='home' or self.view=='manifesto') and m~=nil and m.rank~='owner')
    self.leaveBtn:setX(self.width-182)
    self.leaveBtn:setY(self.view=='home' and self.height-48 or self.height-78)
    self.disbandBtn:setVisible(self.view=='manage' and self.section=='settings' and m~=nil and m.rank=='owner')
    for i,button in ipairs(self.shopButtons) do
        local item=(data().shop or {})[(self.page.shop-1)*4+i]
        local count=item and m and m.purchases and m.purchases[item.id] and m.purchases[item.id].used or 0
        local limited=item and count>=item.limit
        local soldout=item and item.remaining==0
        local enough=item and m and ((m.me and m.me.available) or 0)>=item.price
        button:setVisible(self.view=='shop' and item~=nil)
        button:setEnable(item~=nil and enough and not limited and not soldout and not item.unavailable)
        button:setTitle(item and item.unavailable and tr('ShopCurrencyUnavailable') or soldout and tr('ShopOutOfStock') or limited and tr('LimitReached') or not enough and tr('ContributionShort') or tr('Buy'))
    end
    for i,ops in ipairs(self.memberOps) do
        local r=self:currentRows()[self:rowIndex(i)]
        local active=self.view=='manage' and self.section=='people' and i<=per and r and r.rank~='owner'
        ops.transfer:setVisible(active and m.rank=='owner' or false)
        ops.role:setVisible(active and m.rank=='owner' or false)
        if r then ops.role:setTitle(r.rank=='officer' and tr('DemoteOfficer') or tr('PromoteOfficer'));ops.transfer.tooltip=tr('TransferOwner')..': '..r.name;ops.role.tooltip=r.name;ops.kick.tooltip=r.name end
        ops.kick:setVisible(active and m.permissions and m.permissions.kick and (m.rank=='owner' or r.rank=='member') or false)
    end
    for i,ops in ipairs(self.applicationOps) do
        local r=self:currentRows()[self:rowIndex(i)]
        local active=self.view=='manage' and self.section=='applications' and i<=per and r~=nil
        ops.yes:setVisible(active);ops.no:setVisible(active)
        if r then local message=tostring(r.name or '')..'\n'..tostring(r.message or '');ops.yes.tooltip=message;ops.no.tooltip=message end
        ops.yes:setEnable(m and m.permissions and m.permissions.approve==true or false)
        ops.no:setEnable(m and m.permissions and m.permissions.approve==true or false)
    end
    for i,button in ipairs(self.permControls) do
        local id=({'officerApprove','officerKick','officerEditManifesto'})[i]
        button:setTitle(m and m.roles and m.roles[id] and tr('On') or tr('Off'))
        button.accent=m and m.roles and m.roles[id]==true
        button.glyph=button.accent and 'check' or 'lock'
        button:setEnable(m and m.rank=='owner' or false)
    end
    for _,button in ipairs({self.saveName,self.saveTag,self.saveRgb}) do button:setEnable(m and m.rank=='owner' or false) end
    self.saveManifesto:setEnable(m and m.permissions and m.permissions.manifesto or false)
    for _,field in ipairs({self.settingsName,self.settingsTag,self.rgb[1],self.rgb[2],self.rgb[3]}) do
        if field.setEditable then field:setEditable(m and m.rank=='owner' or false) end
    end
    if self.settingsManifesto.setEditable then self.settingsManifesto:setEditable(m and m.permissions and m.permissions.manifesto or false) end
    self.sectionButtons.applications:setEnable(m and m.permissions and m.permissions.approve or false)

    if self.view=='manage' and self.section=='settings' and m and not self._settingsLoaded then
        self.settingsName:setText(m.name or '');self.settingsTag:setText(m.tag or '')
        self.settingsManifesto:setText(m.manifesto or '')
        local f=G.playerFaction(getSpecificPlayer(0));local values={}
        if f and f.getTagColor then
            local ok,c=pcall(function()return f:getTagColor()end)
            if ok and c then
                for i,key in ipairs({'r','g','b'}) do
                    local success,n=pcall(function()return c[key]end)
                    if not success or tonumber(n)==nil then
                        success,n=pcall(function()return c[({'getR','getG','getB'})[i]](c)end)
                    end
                    if success and tonumber(n) then values[i]=math.floor(math.max(0,math.min(1,n))*255+.5) end
                end
            end
        end
        for i=1,3 do self.rgb[i]:setText(values[i] and tostring(values[i]) or '') end
        self._settingsLoaded=true
    end
end
function W:refresh() self:visibleChildren() end
function W:pollSearch()
    if self.guildSearch and G.trim(self.guildSearch:getInternalText()):lower()~=(self._guildQuery or '') then
        self:visibleChildren()
    end
    local field=self.view=='manage' and self.section=='people' and self.manageSearch or self.view=='members' and self.memberSearch
    if field then
        local value=field:getInternalText()
        if value~=(self._sharedMemberSearch or '') then
            self._sharedMemberSearch=value
            if self.memberSearch~=field then self.memberSearch:setText(value) end
            if self.manageSearch~=field then self.manageSearch:setText(value) end
            self:visibleChildren()
        end
    end
    if self.applicationSearch and self.applicationSearch:getInternalText()~=(self._lastAppSearch or '') then
        self._lastAppSearch=self.applicationSearch:getInternalText();self:visibleChildren()
    end
end
function W:pollForm()
    local m=mine();local owner=m and m.rank=='owner'
    if self.newName then
        local name,tag=self.newName:getInternalText(),self.newTag:getInternalText()
        local validName,validTag=G.validCreateName(name)~=nil,G.validCreateTag(tag)~=nil
        local cost=tonumber(data().config and data().config.createCost) or 0
        local funds=cost==0 or data().wallet~=nil and data().wallet>=cost
        local ready=data().synced==true and data().creationAvailable~=false and (cost==0 or data().economyAvailable~=false)
        self.createBtn:setEnable(validName and validTag and funds and ready and not C.createInFlight)
        self.createBtn:setTitle(C.createInFlight and tr('Creating') or tr('PayCreate'))
        self.createError=G.trim(name)~='' and not validName and tr('NativeNameHint') or G.trim(tag)~='' and not validTag and tr('NativeTagHint') or not ready and tr('CreationUnavailable') or not funds and tr('InsufficientFundsShort') or nil
    end
    if self.settingsName then
        local name=self.settingsName:getInternalText();local tag=self.settingsTag:getInternalText()
        self.saveName:setEnable(owner and G.validCreateName(name)~=nil and G.trim(name)~=(m.name or '') or false)
        self.saveTag:setEnable(owner and G.validCreateTag(tag)~=nil and G.trim(tag)~=(m.tag or '') or false)
        local valid=true
        for _,field in ipairs(self.rgb) do local n=tonumber(field:getInternalText());if not n or n<0 or n>255 then valid=false end end
        self.saveRgb:setEnable(owner and valid or false)
        self.saveManifesto:setEnable(m and m.permissions and m.permissions.manifesto and G.trim(self.settingsManifesto:getInternalText())~=(m.manifesto or '') or false)
    end
end
function W:prerender()
    self:pollSearch();self:pollForm()
    local w,h=self.width,self.height
    T.DrawTexture(self,'Surface_Frame',0,0,w,h)
    -- These are exactly px(5), px(65), px(107) at the reference scale 1.25.
    T.DrawShellHeader(self,6,6,w-13,81,128)
    fill(self,4,134,w-8,1,P.Border,.85)
    local button=self.closeButton
    T.DrawCloseButton(self,button)
    T.DrawTexture(self,'UI_Close',button.x+5,button.y+5,30,30,1,hovered(button) and P.Action or P.White)
    write(self,tr('Title'),105,15,'gold',30,self.width-240,nil,UIFont.Large)
    write(self,getText('IGUI_MewrenJournal_Byline'),109,54,'light',18,self.width-240)
    if self.view=='manage' then panel(self,self.layout.rail);panel(self,self.layout.manage)
    elseif self.view=='browse' then panel(self,self.layout.browseLeft);panel(self,self.layout.browseRight)
    elseif self.view~='home' then panel(self,self.layout.body) end
    -- PZ renders children between prerender() and render(). Paint panels first.
    self:drawPage()
end
function W:renderHome(m,canvas)
    local function rect(source)
        return {x=source.x,y=source.y-L.BodyY-(self.homeScroll or 0),w=source.w,h=source.h}
    end
    local a,b,stats,growth=rect(self.layout.homeHero),rect(self.layout.homeDonate),rect(self.layout.homeStats),rect(self.layout.homeGrowth)
    local cfg=data().config or {};local me=m.me or {};local lv=G.level(m.reputation)
    local lo,nextRep=G.LEVEL_REPUTATION[lv],G.nextRep(m.reputation)
    local compact=a.h<330;local bodySize=compact and 16 or 20
    section(canvas,a,tr('GuildIdentity'),'shield')
    local flagW=math.min(190,math.floor(a.w*.27))
    local fx,fy=a.x+14,a.y+50
    fill(canvas,fx,fy,flagW,a.h-66,P.RowDark)
    illustration(canvas,'guild_standard',fx,fy,flagW,a.h-66)
    local tx=fx+flagW+18;local tw=a.x+a.w-18-tx
    local infoRight=tx+tw-16
    local titleY=a.y+50;local titleH=compact and 30 or 46
    fill(canvas,tx-8,titleY,tw+8,titleH,P.RowDark)
    local tag=tagValue(m.tag)
    local tagW=tag~='' and math.min(tw*.30,measure('['..tag..']',bodySize)+12) or 0
    local levelSize=compact and 23 or 30
    local titleSize=compact and 21 or 26
    local levelW=measure('Lv.'..number(lv),levelSize,UIFont.Medium)+18
    local nameW=infoRight-tx-levelW-tagW-12
    local name=fit(m.name,nameW,titleSize,UIFont.Medium)
    write(canvas,name,tx,titleY+(titleH-titleSize)/2,'light',titleSize,nameW,nil,UIFont.Medium)
    if tag~='' then
        write(canvas,'['..tag..']',tx+measure(name,titleSize,UIFont.Medium)+10,titleY+(titleH-bodySize)/2,'gold',bodySize,tagW)
    end
    write(canvas,'Lv.'..number(lv),infoRight,titleY+(titleH-levelSize)/2,'gold',levelSize,levelW,'right',UIFont.Medium)
    local bonusY=titleY+titleH+9
    icon(canvas,'star',tx,bonusY,22,P.Action)
    write(canvas,tr('CurrentBonus'),tx+31,bonusY,'light',bodySize,tw-112)
    write(canvas,bonusValue(m.reputation),infoRight,bonusY-2,'gold',24,80,'right')
    write(canvas,tr('BonusScopeInline'),tx+31,bonusY+24,'dim',compact and 13 or 15,tw-34)
    local metaY=bonusY+47;local metaH=compact and 24 or 42
    fill(canvas,tx-8,metaY,tw+8,metaH,P.RowDark)
    local memberText=number(#(m.members or {}))..' / '..number(m.cap)
    local memberW=measure(memberText,bodySize+2)
    local my=metaY+(metaH-bodySize)/2
    local memberX=infoRight-memberW
    icon(canvas,'crown',tx,my,bodySize,P.Action)
    write(canvas,tr('Leader')..tostring(m.owner or ''),tx+bodySize+8,my,'dim',bodySize,memberX-tx-bodySize-48)
    icon(canvas,'members',memberX-bodySize-8,my,bodySize,P.TextMuted)
    write(canvas,memberText,infoRight,metaY+(metaH-bodySize-2)/2,'light',bodySize+2,memberW,'right')
    local repY=metaY+metaH+(compact and 8 or 12)
    write(canvas,tr('ReputationLabel'),tx,repY,'dim',bodySize,tw*.40)
    write(canvas,lv==10 and number(m.reputation) or number(m.reputation)..' / '..number(nextRep),tx+tw,repY-1,'gold',bodySize+2,tw*.60,'right')
    local barY=repY+bodySize+(compact and 5 or 12)
    bar(canvas,tx,barY,tw,lv==10 and 1 or (m.reputation-lo)/(nextRep-lo),compact and 6 or 10)
    local untilY=barY+(compact and 13 or 22)
    write(canvas,lv==10 and tr('MaxLevel') or tr('UntilNext')..number(math.max(0,nextRep-(m.reputation or 0))),tx,untilY,'dim',compact and 14 or 19,tw)
    local manifestoY=untilY+(compact and 24 or 38)
    divider(canvas,tx,manifestoY-9,tw)
    write(canvas,tr('Manifesto'),tx,manifestoY,'light',bodySize,tw)
    local textY=manifestoY+bodySize+5
    local manifesto=tagValue(m.manifesto)~='' and m.manifesto or tr('NoManifestoMature')
    local lineH=bodySize+6
    local allLines=lines(manifesto,tw,2048,bodySize)
    local maxLines=math.max(1,math.floor((a.y+a.h-14-textY+6)/lineH))
    self.homeManifestoLines=allLines;self.homeManifestoVisible=maxLines
    self.homeManifestoScroll=math.min(self.homeManifestoScroll or 0,math.max(0,#allLines-maxLines))
    for i=1,maxLines do
        local line=allLines[i+self.homeManifestoScroll]
        if not line then break end
        write(canvas,line,tx,textY+(i-1)*lineH,'dim',bodySize,tw)
    end
    if #allLines>maxLines then
        write(canvas,tr('ManifestoScroll')..'  '..number(self.homeManifestoScroll+1)..' / '..number(#allLines),tx+tw,manifestoY+2,'dim',compact and 14 or 16,tw-measure(tr('Manifesto'),bodySize)-20,'right')
    end

    section(canvas,b,tr('TodayDonation'),'clock',tr('DailyOnce'))
    local d=L.HomeDonation(b,data().usesSoloWallet==true and not self.layout.compactHome)
    local ruleSize=b.h<300 and 18 or 20
    local coinSize=b.h<300 and 86 or 108
    local dx=b.x+coinSize+30;local dw=b.x+b.w-20-dx
    if b.h<310 then
        coinSize=70;dx=b.x+106;dw=b.x+b.w-20-dx
        illustration(canvas,'donation_coins',b.x+18,b.y+48,coinSize,coinSize)
        write(canvas,tr('FixedCost'),dx,b.y+50,'dim',18,dw)
        local amountW=measure(number(cfg.cost),30)
        write(canvas,number(cfg.cost),dx,b.y+77,'gold',30,dw*.45)
        write(canvas,tr('CurrencyName'),dx+amountW+12,b.y+85,'gold',18,math.max(0,dw-amountW-12))
        local cw=(b.w-48)/2
        for i,spec in ipairs({{'star','ContributionLabel',cfg.contribution},{'shield','ReputationLabel',cfg.reputation}}) do
            local x=b.x+18+(i-1)*(cw+12)
            icon(canvas,spec[1],x,b.y+122,18)
            write(canvas,tr(spec[2]),x+25,b.y+122,'dim',18,cw-78)
            write(canvas,'+'..number(spec[3]),x+cw,b.y+121,'gold',20,48,'right')
        end
    else
    illustration(canvas,'donation_coins',b.x+16,d.ruleY+8,coinSize,coinSize)
    write(canvas,tr('FixedCost'),dx,d.ruleY,'dim',ruleSize,dw)
    write(canvas,number(cfg.cost),dx,d.ruleY+29,'gold',32,dw*.45)
    local amountW=measure(number(cfg.cost),32)
    write(canvas,tr('CurrencyName'),dx+amountW+12,d.ruleY+37,'gold',20,math.max(0,dw-amountW-12))
    for i,spec in ipairs({{'star','ContributionLabel',cfg.contribution},{'shield','ReputationLabel',cfg.reputation}}) do
        local y=d.ruleY+78+(i-1)*30
        icon(canvas,spec[1],dx,y,20)
        write(canvas,tr(spec[2]),dx+28,y,'dim',ruleSize,dw-128)
        write(canvas,'+'..number(spec[3]),dx+dw,y-1,'gold',22,100,'right')
    end
    end
    divider(canvas,b.x+18,d.buttonY-14,b.w-36)
    local low=data().wallet~=nil and data().wallet<(tonumber(cfg.cost) or 0)
    local done=m.dayDonated and not m.donationPendingPaid and not m.donationNeedsReview
    local state=m.donationNeedsReview and tr('DonationReviewRequired') or m.donationPendingPaid and tr('ResumePaidDonation') or done and tr('DonationDoneHint') or low and tr('BalanceShortHint') or tr('AvailableDonate')
    icon(canvas,done and 'check' or 'clock',b.x+18,d.stateY,20,done and P.Success or P.TextMuted)
    write(canvas,state,b.x+46,d.stateY,done and 'success' or 'dim',18,b.w-64)
    local balance=tr('AccountBalance')..(data().wallet~=nil and number(data().wallet) or '--')
    local resetW=measure(tr('DonationReset'),17)
    local balanceW=b.w-36-resetW-20
    write(canvas,tr('DonationReset'),b.x+18,d.metaY,'dim',17,resetW)
    write(canvas,balance,b.x+b.w-18,d.metaY,'dim',17,balanceW,'right')

    section(canvas,stats,tr('ContribTitle'),'star',me.pendingRecovery and tr('CharacterRecoveryPending') or nil)
    local cw=stats.w/3
    local labelSize=stats.h<110 and 18 or 21
    local valueSize=stats.h<110 and 22 or 28
    local valueGap=stats.h<110 and 4 or 9
    local labelY=stats.y+38+math.max(4,(stats.h-38-labelSize-valueGap-valueSize)/2)
    for i,spec in ipairs({{'TotalContribution',me.total,'star'},{'WeeklyContribution',me.weekly,'growth'},{'AvailableContribution',me.available,'coin'}}) do
        local x=stats.x+(i-1)*cw
        if i>1 then fill(canvas,x,stats.y+54,1,stats.h-70,P.BorderSoft,.65) end
        icon(canvas,spec[3],x+20,stats.y+38+(stats.h-38-30)/2,30)
        write(canvas,tr(spec[1]),x+68,labelY,'dim',labelSize,cw-90)
        write(canvas,number(spec[2]),x+68,labelY+labelSize+valueGap,'gold',valueSize,cw-90)
    end
    section(canvas,growth,getText('IGUI_WH_weekActivity'),'growth')
    local activity=tonumber(data().weeklyActivity) or 0
    local packs=Honor.packs or {}
    if not packs[1] or not packs[2] or not packs[3] then
        write(canvas,getText('IGUI_WH_rewardUnconfigured'),growth.x+22,growth.y+47,'dim',18,growth.w-44)
        return
    end
    local max=packs[3].threshold
    local compactGrowth=growth.h<230
    local ruleSize=compactGrowth and 16 or 18
    write(canvas,getText('IGUI_WH_activityRule'),growth.x+22,growth.y+47,'gold',ruleSize,growth.w-44)
    local ay=growth.y+78
    icon(canvas,'star',growth.x+22,ay,24,P.TextMuted)
    local label=getText('IGUI_WH_activityTotal')..'  '..number(activity)..' / '..number(max)
    local labelW=math.min(growth.w*.39,measure(label,18)+18)
    write(canvas,label,growth.x+62,ay,'light',18,labelW-20)
    local bx=growth.x+62+labelW;local bw=growth.x+growth.w-32-bx
    bar(canvas,bx,ay+6,bw,activity/max,7)
    canvas:drawRectBorder(bx,ay+6,bw,7,.8,P.Action.r,P.Action.g,P.Action.b)
    for i=1,3 do
        local threshold=packs[i].threshold
        local tick=bx+bw*threshold/max
        fill(canvas,tick,ay+5,1,12,P.Action)
        write(canvas,number(threshold),tick,ay+23,'gold',15,72,'center')
    end
    write(canvas,getText('IGUI_WH_weekBoundary'),growth.x+62,ay+27,'dim',14,labelW-8)
    local ty=growth.y+growth.h-112
    divider(canvas,growth.x+18,ty-10,growth.w-36)
    local tw=(growth.w-36)/3
    for i=1,3 do
        local pack=packs[i];local threshold=pack.threshold
        local x=growth.x+18+(i-1)*tw
        if i>1 then fill(canvas,x,ty,1,74,P.BorderSoft,.65) end
        write(canvas,getText('IGUI_WH_tier'..i)..'  '..number(activity)..' / '..number(threshold),x+12,ty+3,'light',17,tw-125)
    end
    icon(canvas,'clock',growth.x+22,growth.y+growth.h-28,17,P.TextMuted)
    write(canvas,getText('IGUI_WH_packLimit'),growth.x+48,growth.y+growth.h-29,'dim',15,growth.w-70)

end

function W:renderManifesto(m)
    local c=self.layout.body
    section(self,c,tr('Manifesto'),'document')
    write(self,m.name,c.x+20,c.y+51,'gold',21,c.w-40)
    local key,size=self:pageInfo();local start=(self.page[key] or 1)-1
    for i=1,size do
        local value=self.manifestoLines[start*size+i];if not value then break end
        write(self,value,c.x+24,c.y+85+(i-1)*26,tagValue(m.manifesto)=='' and 'dim' or 'light',20,c.w-48)
    end
end
function W:renderBrowse()
    local a,b=self.layout.browseLeft,self.layout.browseRight
    local guilds=self.filteredGuilds or data().guilds or {}
    local total=#(data().guilds or {})
    local searching=(self._guildQuery or '')~=''
    section(self,a,tr('Browse'),'shield',searching and tr('GuildSearchCount')..number(#guilds)..' / '..number(total) or tr('GuildCount')..number(total))
    icon(self,'search',a.x+20,a.y+59,20,P.TextMuted)
    write(self,tr('GuildName'),a.x+30,a.y+103,'dim',18,a.w-305)
    write(self,tr('TableLevel'),a.x+a.w-284,a.y+103,'dim',18,66)
    write(self,tr('TableMembers'),a.x+a.w-213,a.y+103,'dim',18,85)
    write(self,tr('TableAction'),a.x+a.w-63,a.y+103,'dim',18,90,'center')
    divider(self,a.x+18,a.y+127,a.w-36)
    local _,per=self:pageInfo()
    for i=1,per do
        local row=guilds[self:rowIndex(i)];if not row then break end
        local y=a.y+134+(i-1)*L.RowHeight
        fill(self,a.x+18,y,a.w-36,L.RowHeight-3,i%2==1 and P.RowDark or P.RowLight)
        icon(self,'shield',a.x+28,y+10,21,P.TextMuted)
        local tag=tagValue(row.tag)
        write(self,row.name,a.x+59,y+(tag~='' and 4 or 12),'light',18,a.w-351)
        if tag~='' then write(self,tag,a.x+59,y+25,'gold',16,a.w-351) end
        write(self,'Lv.'..number(row.level),a.x+a.w-284,y+12,'gold',18,65)
        write(self,number(row.members)..' / '..number(row.cap),a.x+a.w-213,y+12,'dim',17,87)
    end
    if #guilds==0 then
        icon(self,total>0 and 'search' or 'shield',a.x+a.w/2-31,a.y+177,62,P.TextWeak)
        write(self,tr(total>0 and 'NoGuildSearchResults' or 'NoGuildsTitle'),a.x+a.w/2,a.y+256,'light',21,a.w-60,'center')
        paragraph(self,tr(total>0 and 'GuildSearchHelp' or 'NoGuildsHelp'),a.x+36,a.y+296,a.w-72,3,'dim',17)
    end
    divider(self,a.x+18,a.y+a.h-60,a.w-36)
    local key,size,count=self:pageInfo()
    write(self,tr('Page')..number(self.page[key] or 1)..tr('Of')..number(math.max(1,math.ceil(count/size))),a.x+a.w-20,a.y+a.h-39,'dim',18,a.w-278,'right')
    section(self,b,tr('CreateGuild'),'document')
    write(self,tr('RequiredName'),b.x+20,b.y+60,'dim',18,b.w-40)
    write(self,tr('RequiredTag'),b.x+20,b.y+129,'dim',18,b.w-40)
    write(self,tr('TagDisplayHint'),b.x+20,b.y+199,'dim',16,b.w-40)
    local paymentY=self.layout.browsePaymentY
    card(self,b.x+20,paymentY,b.w-40,96)
    icon(self,'coin',b.x+35,paymentY+13,23)
    write(self,tr('CreateFee'),b.x+69,paymentY+15,'dim',18,b.w-90)
    local cost=tonumber(data().config and data().config.createCost) or 0
    write(self,number(cost)..' '..tr('CurrencyName'),b.x+b.w-35,paymentY+44,'gold',25,b.w-70,'right')
    write(self,tr('Balance')..(data().wallet~=nil and number(data().wallet) or tr('BalanceUnknown')),b.x+35,paymentY+73,'dim',17,b.w-70)
    local notice=tostring(C.notice or '')
    local message=self.createError or (notice~='' and tr('SystemNotice')..notice) or tr('CreatePaymentNote')
    paragraph(self,message,b.x+20,paymentY+165,b.w-40,3,self.createError and 'gold' or 'dim',17)
end
function W:tableRow(r,i,rect,manage,applications)
    local offset=manage and not applications and 209 or 163
    local y=rect.y+offset+(i-1)*L.RowHeight
    fill(self,rect.x+18,y,rect.w-36,L.RowHeight-3,i%2==1 and P.RowDark or P.RowLight)
    if applications then
        local available=rect.w-260;local nameW=math.floor(available*.40)
        icon(self,'document',rect.x+28,y+10,20,P.TextMuted)
        write(self,r.name,rect.x+56,y+11,'light',18,nameW-38)
        write(self,tagValue(r.message)~='' and r.message or tr('NoApplicationMessage'),rect.x+30+nameW,y+11,'dim',18,available-nameW-12)
    elseif manage then
        local available=rect.w-410;local nameW=math.floor(available*.44);local rankW=math.floor(available*.30)
        icon(self,roleIcon(r.rank),rect.x+28,y+10,21,r.rank=='owner' and P.Action or P.TextMuted)
        write(self,r.name,rect.x+57,y+11,'light',19,nameW-41)
        write(self,rankName(r.rank),rect.x+30+nameW,y+11,'gold',18,rankW-12)
        write(self,number(r.total),rect.x+30+nameW+rankW,y+11,'light',19,available-nameW-rankW-8)
        if r.rank=='owner' then write(self,tr('LeaderFixed'),rect.x+rect.w-270,y+12,'dim',16,240) end
    else
        local cols={.03,.43,.64,.84};local widths={.38,.18,.18,.13}
        icon(self,roleIcon(r.rank),rect.x+math.floor(rect.w*.03),y+10,21,r.rank=='owner' and P.Action or P.TextMuted)
        for j,v in ipairs({r.name,rankName(r.rank),number(r.weekly),number(r.total)}) do
            local pad=j==1 and 29 or 0
            write(self,v,rect.x+math.floor(rect.w*cols[j])+pad,y+11,j==2 and 'gold' or 'light',18,math.floor(rect.w*widths[j])-pad)
        end
    end
end
function W:renderMembers(m)
    local c=self.layout.body
    section(self,c,tr('Members'),'members',number(#(m.members or {}))..' / '..number(m.cap))
    write(self,tr('MemberSearchHint'),c.x+20,c.y+52,'dim',18,c.w-40)
    icon(self,'search',c.x+20,c.y+94,20,P.TextMuted)
    for i,key in ipairs({'MemberName','MemberRank','MemberWeekly','MemberTotal'}) do
        write(self,tr(key),c.x+math.floor(c.w*({.03,.43,.64,.84})[i]),c.y+139,'dim',18,c.w*({.38,.18,.18,.13})[i])
    end
    divider(self,c.x+18,c.y+162,c.w-36)
    local _,per=self:pageInfo();local rows=self:currentRows()
    for i=1,per do local r=rows[self:rowIndex(i)];if not r then break end;self:tableRow(r,i,c) end
    if #rows==0 then write(self,tr('NoSearchResults'),c.x+30,c.y+195,'dim',18,c.w-60) end
end
function W:renderShop(m)
    local c=self.layout.body
    section(self,c,tr('Shop'),'supplies',tr('AvailableContribution')..'  '..number(m.me and m.me.available))
    write(self,tr('ShopUsageNote'),c.x+20,c.y+48,'dim',18,c.w-40)
    local shop=data().shop or {}
    if #shop==0 then
        icon(self,'supplies',c.x+c.w/2-36,c.y+c.h/2-85,72,P.TextWeak)
        write(self,tr('ShopEmpty'),c.x+c.w/2,c.y+c.h/2+3,'light',23,c.w-60,'center')
        write(self,tr('ShopEmptyHint'),c.x+c.w/2,c.y+c.h/2+42,'dim',18,c.w-60,'center')
    end
    for i=1,4 do
        local item=shop[(self.page.shop-1)*4+i]
        if item then
        local x=c.x+20+((i-1)%2)*(self.shopCellW+16)
        local y=c.y+72+math.floor((i-1)/2)*(self.shopCellH+12)
        local cw,ch=self.shopCellW,self.shopCellH
        card(self,x,y,cw,ch)
        fill(self,x+12,y+12,66,66,P.ControlFill)
        productIcon(self,item,x+22,y+22,46)
        write(self,itemName(item),x+92,y+17,'light',22,cw-108)
        write(self,tr('PerRedemption')..number(item.count),x+92,y+50,'dim',18,cw-108)
        local n=m.purchases and m.purchases[item.id] and m.purchases[item.id].used or 0
        if ch>=210 then
            write(self,tr('DailyLimit')..number(item.limit),x+16,y+96,'dim',18,cw*.52-16)
            write(self,tr('Bought')..number(n)..' / '..number(item.limit),x+cw-16,y+96,'dim',18,cw*.45,'right')
            write(self,item.remaining==-1 and tr('UnlimitedStock') or tr('StockRemaining')..number(item.remaining),x+16,y+126,'dim',16,cw-32)
        end
        icon(self,'star',x+16,y+ch-92,23)
        write(self,number(item.price),x+49,y+ch-93,'gold',27,cw*.50-49)
        local available=math.max(0,item.limit-n)
        write(self,item.unavailable and tr('ShopCurrencyUnavailable') or item.remaining==0 and tr('ShopOutOfStock') or available==0 and tr('LimitReached') or tr('RemainingLimit')..number(available),x+cw-16,y+ch-86,'dim',16,cw*.46,'right')
        end
    end
end
function W:renderManage(m)
    local c=self.layout.manage
    local title=({people='PeopleManage',applications='Approvals',roles='RoleSettings',settings='GuildSettings',upgrade='Upgrade'})[self.section]
    local glyph=({people='members',applications='document',roles='crown',settings='gear',upgrade='growth'})[self.section]
    section(self,c,tr(title),glyph,self.section=='people' and m.rank=='owner' and tr('OfficerManageHint') or nil)
    if self.section=='people' then
        local officers=0;for _,r in ipairs(m.members or {}) do if r.rank=='officer' then officers=officers+1 end end
        local cw=math.floor((c.w-56)/3)
        for i,spec in ipairs({{'GuildMemberCount',number(#m.members)..' / '..number(m.cap),'members'},{'OfficerCount',number(officers),'shield'},{'YourRank',rankName(m.rank),'crown'}}) do
            local x=c.x+20+(i-1)*(cw+8)
            card(self,x,c.y+52,cw,65);icon(self,spec[3],x+12,c.y+72,23,P.TextMuted)
            write(self,tr(spec[1]),x+44,c.y+61,'dim',17,cw-56)
            write(self,spec[2],x+44,c.y+83,'gold',20,cw-56)
        end
        icon(self,'search',c.x+20,c.y+139,20,P.TextMuted)
        local available=c.w-315;local nameW=math.floor(available*.44);local rankW=math.floor(available*.30)
        for _,spec in ipairs({{'MemberName',30,nameW-12},{'MemberRank',30+nameW,rankW-12},{'MemberTotal',30+nameW+rankW,available-nameW-rankW},{'Actions',c.w-276,256}}) do
            write(self,tr(spec[1]),c.x+spec[2],c.y+185,'dim',18,spec[3])
        end
        divider(self,c.x+18,c.y+208,c.w-36)
        local _,per=self:pageInfo();local rows=self:currentRows()
        for i=1,per do local r=rows[self:rowIndex(i)];if not r then break end;self:tableRow(r,i,c,true) end
        if #rows==0 then write(self,tr('NoSearchResults'),c.x+30,c.y+242,'dim',18,c.w-60) end
    elseif self.section=='applications' then
        write(self,tr('ApplicationCount')..number(#(m.applications or {})),c.x+20,c.y+52,'dim',18,c.w-40)
        icon(self,'search',c.x+20,c.y+94,20,P.TextMuted)
        local available=c.w-260;local nameW=math.floor(available*.40)
        write(self,tr('MemberName'),c.x+30,c.y+139,'dim',18,nameW-12)
        write(self,tr('ApplicationMessage'),c.x+30+nameW,c.y+139,'dim',18,available-nameW-12)
        write(self,tr('Actions'),c.x+c.w-220,c.y+139,'dim',18,200)
        divider(self,c.x+18,c.y+162,c.w-36)
        local _,per=self:pageInfo();local rows=self:currentRows()
        for i=1,per do local r=rows[self:rowIndex(i)];if not r then break end;self:tableRow(r,i,c,true,true) end
        if #rows==0 then
            icon(self,'document',c.x+c.w/2-26,c.y+220,52,P.TextWeak)
            write(self,#(m.applications or {})==0 and tr('ApplicationsEmpty') or tr('NoSearchResults'),c.x+c.w/2,c.y+288,'light',21,c.w-60,'center')
            write(self,tr('ApplicationEmptyHelp'),c.x+c.w/2,c.y+325,'dim',18,c.w-60,'center')
        end
    elseif self.section=='roles' then
        paragraph(self,tr('RankHint'),c.x+24,c.y+56,c.w-48,2,'dim',19)
        local roleLayout=L.RoleCards(c)
        for i,spec in ipairs({{'OfficerApprove','ApproveScope','document'},{'OfficerKick','KickScope','members'},{'OfficerManifesto','ManifestoScope','document'}}) do
            local y=roleLayout.top+(i-1)*roleLayout.stride
            card(self,c.x+20,y,c.w-40,roleLayout.height)
            icon(self,spec[3],c.x+36,y+(roleLayout.height-28)/2,28,P.TextMuted)
            write(self,tr(spec[1]),c.x+78,y+12,'light',20,c.w-270)
            write(self,tr(spec[2]),c.x+78,y+42,'dim',16,c.w-270)
        end
        divider(self,c.x+24,roleLayout.dividerY,c.w-48)
        icon(self,'crown',c.x+24,roleLayout.dividerY+20,24)
        paragraph(self,tr('OwnerPermissionNote'),c.x+60,roleLayout.dividerY+20,c.w-84,2,'dim',18)
    elseif self.section=='settings' then
        write(self,m.name,c.x+20,c.y+49,'gold',20,c.w*.57)
        write(self,tr('YourRank')..rankName(m.rank),c.x+c.w-20,c.y+51,'dim',18,c.w*.37,'right')
        for i,key in ipairs({'GuildName','GuildTag','TagColor'}) do write(self,tr(key),c.x+20,c.y+87+(i-1)*60,'dim',19,180) end
        local cfg=data().config or {}
        local settingsLayout=L.Settings(c)
        write(self,tr('RenameFee')..number(cfg.renameCost or 0)..' '..tr('CurrencyName'),settingsLayout.fieldX,c.y+117,'dim',16,settingsLayout.fieldW)
        write(self,tr('TagFee')..number(cfg.tagCost or 0)..' '..tr('CurrencyName'),settingsLayout.fieldX,c.y+177,'dim',16,settingsLayout.fieldW)
        local previewX=settingsLayout.fieldX+234
        local previewW=math.max(0,math.min(34,settingsLayout.fieldW-234))
        local r,g,b=tonumber(self.rgb[1]:getInternalText()),tonumber(self.rgb[2]:getInternalText()),tonumber(self.rgb[3]:getInternalText())
        if r and g and b and r>=0 and r<=255 and g>=0 and g<=255 and b>=0 and b<=255 then
            if previewW>=12 then
                fill(self,previewX,c.y+200,previewW,34,{r=r/255,g=g/255,b=b/255})
                self:drawRectBorder(previewX,c.y+200,previewW,34,.8,P.Border.r,P.Border.g,P.Border.b)
            end
        else
            local hintW=math.max(0,settingsLayout.fieldW-234)
            if hintW>=measure(tr('RgbHint'),16) then
                write(self,tr('RgbHint'),previewX,c.y+208,'dim',16,hintW)
            else
                write(self,tr('RgbHint'),settingsLayout.fieldX,c.y+240,'dim',16,settingsLayout.fieldW)
            end
        end
        write(self,tr('Manifesto'),c.x+20,c.y+249,'dim',18,c.w-40)
        write(self,tr('SettingsHint'),c.x+20,c.y+c.h-32,'dim',18,c.w-40)
    elseif self.section=='upgrade' then
        local lv=G.level(m.reputation);local nextRep=G.nextRep(m.reputation);local lo=G.LEVEL_REPUTATION[lv]
        local compact=c.h<500
        local top=c.y+(compact and 56 or 68)
        local tileW,tileH=154,compact and 150 or 174
        card(self,c.x+24,top,tileW,tileH)
        icon(self,'shield',c.x+24+(tileW-32)/2,top+18,32)
        write(self,'Lv.'..number(lv),c.x+24+tileW/2,top+63,'gold',38,tileW-24,'center',UIFont.Medium)
        write(self,tr('GuildLevelLabel'),c.x+24+tileW/2,top+tileH-38,'dim',19,tileW-24,'center')
        local tx=c.x+206;local tw=c.w-230
        write(self,tr('ReputationLabel'),tx,top+4,'dim',22,tw*.38)
        write(self,lv==10 and number(m.reputation) or number(m.reputation)..' / '..number(nextRep),tx+tw,top+2,'gold',26,tw*.60,'right')
        bar(self,tx,top+48,tw,lv==10 and 1 or (m.reputation-lo)/(nextRep-lo),12)
        write(self,tr('SkillBonus')..bonusValue(m.reputation),tx,top+80,'light',24,tw)
        write(self,tr('MemberLimit')..number(m.cap),tx,top+124,'dim',21,tw)
        local nextY=top+tileH+(compact and 22 or 32)
        card(self,c.x+24,nextY,c.w-48,compact and 100 or 112)
        write(self,lv==10 and tr('MaxLevel') or tr('NextGrowth')..bonusValue(G.LEVEL_REPUTATION[lv+1]),c.x+44,nextY+18,'gold',24,c.w-88)
        if lv<10 then write(self,tr('CapShort')..number(5+lv*3),c.x+44,nextY+60,'dim',21,c.w-88) end
        paragraph(self,tr('GrowthAutoHint'),c.x+24,nextY+(compact and 120 or 136),c.w-48,2,'dim',19)
    end
end
function W:drawPage()
    local m=mine()
    if self.view=='browse' then self:renderBrowse()
    elseif self.view=='home' and m then -- painted by the clipped home viewport
    elseif self.view=='manifesto' and m then self:renderManifesto(m)
    elseif self.view=='members' and m then self:renderMembers(m)
    elseif self.view=='shop' and m then self:renderShop(m)
    elseif self.view=='manage' and m then self:renderManage(m) end
    local key,size,count=self:pageInfo()
    if key and self.view~='browse' and not(key=='shop' and count==0) then write(self,tr('Page')..number(self.page[key] or 1)..tr('Of')..number(math.max(1,math.ceil(count/size))),268,self.height-72,'dim',16,self.width-445) end
    local notice=tostring(C.notice or '')
    if self.view~='browse' and notice~='' then
        local x=self.view=='home' and self.layout.compactHome and data().usesSoloWallet==true and 322 or 28
        local reserve=self.view=='home' and m and m.rank~='owner' and 200 or 28
        write(self,tr('SystemNotice')..notice,x,self.height-33,'dim',18,self.width-x-reserve)
    end
end
function W:render() end
function W:onMouseDown(x,y)
    if y<=L.HeaderHeight then
        self.draggingTitle=true;self:setCapture(true);self:bringToTop();return true
    end
    return false
end
function W:onMouseWheel(delta)
    if self.view=='home' and self.homeManifestoLines and #self.homeManifestoLines>(self.homeManifestoVisible or 0) then
        self.homeManifestoScroll=math.max(0,math.min(#self.homeManifestoLines-self.homeManifestoVisible,(self.homeManifestoScroll or 0)+delta))
        return true
    end
    return false
end
function W:onMouseMove(dx,dy)
    if self.draggingTitle then self:setX(self.x+dx);self:setY(self.y+dy);return true end
    return false
end
function W:onMouseMoveOutside(dx,dy) return self:onMouseMove(dx,dy) end
function W:finishDrag()
    self.draggingTitle=false;self:setCapture(false)
    local core=getCore()
    self:setX(math.max(0,math.min(core:getScreenWidth()-self.width,self.x)))
    self:setY(math.max(0,math.min(core:getScreenHeight()-self.height,self.y)))
end
function W:onMouseUp() self:finishDrag();return true end
function W:onMouseUpOutside() self:finishDrag();return true end
