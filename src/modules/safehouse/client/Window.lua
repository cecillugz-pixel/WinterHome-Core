require 'ISUI/ISPanel'
local C=require 'MewrenSafehouse/Client'
local S=require 'MewrenSafehouse/Shared'
local L=require 'MewrenSafehouse/Localization'
local Base=require 'MewrenActivity/Journal/MAC_JournalWindow'
local Kit=MAC_JournalKit
local Style,Theme=Kit.Style,Kit.Theme
local P=require 'MewrenTrading/ui/primitives'
local Layer=require 'MewrenTrading/ui/modal_layer'
local MarketTheme=require 'MewrenTrading/ui/theme'
local Selector=require 'MewrenSafehouse/AreaSelector'
local Map=require 'MewrenSafehouse/Map'
MewrenSafehouseWindow=Base:derive('MewrenSafehouseWindow')
local W=MewrenSafehouseWindow
local colors=Style.colors
local tr=L.text
local function unit(ui) return ui.whScale or 1 end
local function px(ui,value) return math.floor(value*unit(ui)+.5) end
local function text(ui,value,x,y,width,color,size)
    local u=unit(ui);local font=UIFont.Small;size=(size or 21)*u
    value=Style.fit(tostring(value or ''),font,size,(width or 10000)*u)
    Style.text(ui,value,px(ui,x),px(ui,y),font,color or colors.Text,size,true)
end
local function add(parent,widget)
    widget:initialise();parent:addChild(widget);return widget
end
function W:new()
    -- This is the actual activity/notice journal shell, including its lifecycle.
    local o=Base.new(self,{title=tr('FullTitle'),byline=getText('IGUI_MewrenJournal_Byline'),
        section='home',tabs={{id='home',label=tr('Home')},{id='manage',label=tr('Manage')},{id='map',label=tr('Map')}}})
    o.whScale=o.scale;o.page='home';o.controls={}
    return o
end
function W:button(parent,label,x,y,w,callback,variant)
    local b=P.CreateButton(px(parent,x),px(parent,y),px(parent,w),px(parent,34),label,self,callback,variant or 'muted')
    b.ymFontSize=20*unit(parent)
    return add(parent,b)
end
function W:entry(parent,x,y,w,hint,callback)
    local e=P.CreateTextEntry(px(parent,x),px(parent,y),px(parent,w),'',{maxTextLength=128,height=px(parent,34)})
    e.target=self;e.onTextChangeFunction=callback;e.tooltip=hint
    local render=e.render
    e.render=function(field)
        if render then render(field) end
        if field:getText()=='' and hint then text(field,hint,8,8,w-16,colors.TextWeak,18) end
    end
    e.whScale=unit(parent)
    return add(parent,e)
end
function W:confirm(message,callback)
    local u=self.scale;local core=getCore();local width,height=math.floor(520*u),math.floor(220*u)
    local modal=P.CreateModal((core:getScreenWidth()-width)/2,(core:getScreenHeight()-height)/2,width,height,{title=tr('ConfirmTitle')})
    modal.whScale=u;modal:initialise();modal:instantiate()
    function modal:render()
        for index,line in ipairs(Style.wrap(message,UIFont.Small,18*u,self.width-40*u)) do
            Style.text(self,line,20*u,(70+(index-1)*25)*u,UIFont.Small,colors.Text,18*u,true)
        end
    end
    local function close()Layer.Close(modal) end
    self:button(modal,tr('Confirm'),235,166,120,function()close();callback()end,'danger')
    self:button(modal,tr('Cancel'),375,166,120,close)
    Layer.Open(modal,self)
end
function W:createPages()
    if self.whPagesCreated then return end
    self.whPagesCreated=true
    local u=self.scale;local pw=1184
    local bodyY=self.shellMetrics.BodyTop
    local bodyHeight=self.height-bodyY-self:sz(32)
    local ph=bodyHeight/u
    for _,id in ipairs({'home','manage','map'}) do
        local pane=add(self,ISPanel:new(self:sz(28),bodyY,self:sz(pw),bodyHeight))
        pane.background=false;pane.border=false;pane.whScale=u
        self.pages[id]=pane
    end
    local home=self.pages.home
    local window=self
    self.cardHeight=270
    local actionY=self.cardHeight-50
    self.buy=self:button(home,tr('Buy'),pw-190,actionY,170,function()self:selectArea('buy')end,'action')
    self.expand=self:button(home,tr('Expand'),pw-190,actionY,170,function()self:selectArea('expand')end,'action')
    self.redraw=self:button(home,tr('Redraw'),pw-570,actionY,175,function()self:selectArea('redraw')end,'action')
    self.shrink=self:button(home,tr('Shrink'),pw-380,actionY,175,function()self:selectArea('shrink')end,'action')
    self.search=self:entry(home,210,296,pw-420,tr('SearchHint'),function()self:refreshJoined()end)
    self:button(home,tr('Search'),pw-190,296,170,function()self:refreshJoined()end)
    self.joined=add(home,P.CreateList(0,px(home,342),px(home,pw),px(home,math.max(80,ph-394))))
    self.joined.whScale=u;self.joined.itemheight=px(home,46)
    self.joined.doDrawItem=function(list,y,item)
        local r=item.item
        local label=r.invite and tr('InvitationRow',r.title,r.inviter)
            or tr('HouseRow',r.name,r.owner,r.area,tr(r.role=='owner' and 'HistoricalOwner' or 'Member'),tr(r.expired and 'Expired' or 'Valid'))
        text(list,label,12,y/u+11,pw-24,nil,20)
        if list.selected==item.index then list:drawRectBorder(1,y,list.width-3,px(list,44),.7,colors.Action.r,colors.Action.g,colors.Action.b) end
        return y+px(list,46)
    end
    self:button(home,tr('ViewDetails'),0,ph-42,170,function()
        local item=self.joined.items[self.joined.selected]
        if item and not item.item.invite then self:showJoinedDetails(item.item.id) end
    end)
    self:button(home,tr('LeaveSelected'),185,ph-42,190,function()
        local item=self.joined.items[self.joined.selected]
        if item and not item.item.invite then self:confirm(tr('LeaveConfirm',item.item.name),function()C.send('Leave',{houseId=item.item.id})end) end
    end)
    self.reloadRoomTags=self:button(home,tr('RoomTagsReload'),390,ph-42,215,function()
        C.roomTagsStatus=tr('RoomTagsReloading')
        if not C.send('ReloadRoomTags',{}) then C.roomTagsStatus=tr('RoomTagsReloadFailed') end
    end,'muted')
    self.reloadRoomTags:setVisible(false)
    self:button(home,tr('Accept'),pw-350,ph-42,160,function()
        local item=self.joined.items[self.joined.selected];if item and item.item.invite then C.send('Accept',{inviteId=item.item.id}) end
    end,'action')
    self:button(home,tr('Decline'),pw-175,ph-42,160,function()
        local item=self.joined.items[self.joined.selected];if item and item.item.invite then C.send('Decline',{inviteId=item.item.id}) end
    end)
    function home:prerender()
        Theme.DrawSurface(self,'Surface_Panel',0,0,self.width,px(self,270))
        Style.rule(self,0,px(self,283),self.width,.65)
    end
    local function fact(pane,label,value,column,row)
        local x=20+column*390;local y=84+row*57
        text(pane,tr(label),x,y,362,colors.TextMuted,17)
        text(pane,tostring(value or ''),x,y+22,362,colors.Text,21)
    end
    function home:render()
        local r=C.row(C.data.primary)
        text(self,tr('PersonalHouse'),20,12,pw-220,colors.Action,22)
        if not r then
            local owned=false;for _,v in ipairs(C.data.houses or {}) do if v.role=='owner' then owned=true end end
            text(self,tr(owned and 'LegacyOwnership' or 'NoPersonalHouse'),20,77,pw-50,nil,24)
            text(self,tr('PurchaseEligibility'),20,124,pw-50,colors.TextMuted,20)
            if owned then text(self,tr('LegacyOwnershipHint'),20,169,pw-50,colors.TextMuted,20) end
        else
            local created=r.created>0 and os.date('%Y-%m-%d',math.floor(r.created/1000)) or tr('CreatedUnknown')
            local expiry=r.expires>0 and os.date('%Y-%m-%d %H:%M',math.floor(r.expires/1000)) or tr('NoReclamation')
            local delta=getTimestampMs()-(C.receivedAt or getTimestampMs())
            local left=r.expires>0 and tr('Hours',math.max(0,math.floor((r.expires-((C.data.serverTime or 0)+delta))/3600000))) or tr('Unlimited')
            text(self,r.name,20,43,pw-50,colors.Text,26)
            text(self,tr(r.expired and 'Expired' or 'OwnershipValid'),pw-175,15,155,r.expired and colors.Danger or colors.Success,19)
            fact(self,'OwnerLabel',r.owner,0,0)
            fact(self,'CoordinatesLabel',tr('CoordinatesValue',r.x,r.y),1,0)
            fact(self,'SizeAreaLabel',tr('SizeAreaValue',r.w,r.h,r.area),2,0)
            fact(self,'MembersLabel',tr('MemberCountValue',r.members),0,1)
            fact(self,'CreatedLabel',created,1,1)
            fact(self,'RenewedLabel',os.date('%Y-%m-%d %H:%M',math.floor(r.lastVisited/1000)),2,1)
            fact(self,'ExpiresLabel',expiry,0,2)
            fact(self,'RemainingLabel',left,1,2)
        end
        text(self,tr('JoinedHouses'),0,301,200,colors.Action,22)
        if window.canReloadRoomTags and C.roomTagsStatus then
            text(self,C.roomTagsStatus,610,ph-35,pw-350-610-8,colors.TextMuted,17)
        end
    end
    self:buildManage(self.pages.manage,pw,ph)
    local map=self.pages.map
    self.mapCanvas=add(map,Map:new(0,0,px(map,pw),px(map,ph)))
    map.stopDrag=function()self.mapCanvas:stopDrag()end
    self:refresh()
end
function W:buildManage(pane,pw,ph)
    local layout=Style.layout(pw,ph,1)
    local left,right=layout.rail,layout.rightX
    self.members=add(pane,P.CreateList(0,px(pane,80),px(pane,left),px(pane,math.max(90,ph-330))))
    self.members.whScale=self.scale;self.members.itemheight=px(pane,36)
    self.members.doDrawItem=function(list,y,item)
        local r=C.details[self.selected] or C.row(self.selected)
        text(list,tr(r and item.item==r.owner and 'OwnerMemberRow' or 'MemberRow',item.item),10,y/self.scale+8,left-20)
        if list.selected==item.index then list:drawRectBorder(0,y,list.width,px(list,35),.5,colors.Action.r,colors.Action.g,colors.Action.b) end
        return y+px(list,36)
    end
    self.online=add(pane,P.CreateComboBox(0,px(pane,ph-235),px(pane,left),self,function()
        local option=self.online.options[self.online.selected]
        if option and option.data then self.inviteEntry:setText(option.data) end
    end,{height=px(pane,34)}))
    self.inviteEntry=self:entry(pane,0,ph-190,left-130,tr('UsernameHint'))
    self.invite=self:button(pane,tr('Invite'),left-120,ph-190,120,function()C.send('Invite',{houseId=self.selected,target=self.inviteEntry:getText()})end,'action')
    self.remove=self:button(pane,tr('Remove'),0,ph-145,180,function()
        local item=self.members.items[self.members.selected]
        if item then self:confirm(tr('RemoveConfirm',item.item),function()C.send('Remove',{houseId=self.selected,target=item.item})end) end
    end)
    self.toggles={}
    local fields={{'membersInvite','MembersInvite'},{'protectAnimals','ProtectAnimals'},{'memberBuild','MemberBuild'},{'memberUse','MemberUse'},{'memberMove','MemberMove'},{'memberFarm','MemberFarm'}}
    for i,f in ipairs(fields) do local key=f[1]
        local column=math.floor((i-1)/3)
        local line=(i-1)%3
        local half=(pw-right)/2
        local x=right+column*half
        local toggle=P.CreateToggle(px(pane,x),px(pane,75+line*57),px(pane,60),self,function(_,_,value)
            -- Keep the shared toggle's clicked value until the authoritative reply.
            if not C.send('Policy',{houseId=self.selected,field=key,value=value}) then self:refreshManage() end
        end,{value=false})
        toggle:setHeight(px(pane,34));self.toggles[key]=add(pane,toggle)
        if key=='protectAnimals' then toggle.tooltip=tr('AnimalProtectionHint') end
    end
    -- Owner-only vanilla respawn preference; changed only by an explicit click.
    self.ownerRespawn=add(pane,P.CreateToggle(px(pane,right),px(pane,245),px(pane,60),self,function(_,_,value)
        if not C.send('OwnerRespawn',{houseId=self.selected,value=value}) then self:refreshManage() end
    end,{value=false}))
    self.ownerRespawn:setHeight(px(pane,34))
    self.renameEntry=self:entry(pane,right,290,pw-right-145,tr('NameHint'))
    self.rename=self:button(pane,tr('Rename'),pw-135,290,135,function()C.send('Rename',{houseId=self.selected,title=self.renameEntry:getText()})end)
    self.transferEntry=self:entry(pane,right,338,pw-right-145,tr('TransferHint'))
    self.transfer=self:button(pane,tr('Transfer'),pw-135,338,135,function()
        local target=self.transferEntry:getText();self:confirm(tr('TransferConfirm',target),function()C.send('Transfer',{houseId=self.selected,target=target,confirm=true})end)
    end)
    self.delete=self:button(pane,tr('Delete'),right,390,180,function()
        self:confirm(tr('DeleteConfirm'),function()C.send('Delete',{houseId=self.selected,confirm=true})end)
    end,'danger')
    self.ownerControls={self.members,self.online,self.inviteEntry,self.invite,self.remove,self.renameEntry,self.rename,self.transferEntry,self.transfer,self.delete,self.ownerRespawn}
    for _,toggle in pairs(self.toggles)do self.ownerControls[#self.ownerControls+1]=toggle end
    function pane:render()
        local own=C.row(C.data.primary)
        if not own or own.role~='owner' then
            text(self,tr('ManageNoHouse'),20,40,pw-40,colors.Action,25)
            text(self,tr('ManageNoHouseHint'),20,90,pw-40,colors.TextMuted,21)
            return
        end
        text(self,tr('ManageHeading',own.name),0,0,pw,colors.Action,24)
        text(self,tr('MembersHeading'),0,47,left,colors.Action,20)
        text(self,tr('PermissionsHeading'),right,47,pw-right,colors.Action,20)
        text(self,tr('RespawnHere'),right+70,251,pw-right-78,colors.Text,18)
        for i,f in ipairs(fields) do
            local column=math.floor((i-1)/3)
            local line=(i-1)%3
            local half=(pw-right)/2
            text(self,tr(f[2]),right+column*half+70,81+line*57,half-78,colors.Text,18)
        end
    end
end
function W:refreshJoined()
    if not self.joined then return end
    local index=self.joined.selected;local query=(self.search:getText() or ''):lower();self.joined:clear()
    for _,r in ipairs(C.data.houses or {}) do
        if r.id~=C.data.primary and (query=='' or (r.name..' '..r.owner):lower():find(query,1,true)) then self.joined:addItem(r.name,r) end
    end
    for _,v in ipairs(C.data.invites or {}) do local row=S.copy(v);row.invite=true;self.joined:addItem(row.title,row) end
    self.joined.selected=math.max(1,math.min(index or 1,#self.joined.items))
end
function W:refreshManage()
    local primary=C.row(C.data.primary)
    local own=primary and primary.role=='owner'
    self.selected=own and primary.id or nil
    local detail=own and C.details[self.selected] or nil
    local r=detail or (own and primary or nil)
    for _,control in ipairs(self.ownerControls or {})do control:setVisible(own==true)end
    self.members:clear();self.online:clear()
    if r then
        for _,name in ipairs((primary and primary.players) or r.players or {})do self.members:addItem(name,name)end
        self.members.selected=math.max(1,math.min(self.members.selected or 1,#self.members.items))
        self.online:addOptionWithData(tr('OnlineHint'),nil)
        local names={};for name in pairs(r.online or {})do names[#names+1]=name end;table.sort(names)
        for _,name in ipairs(names)do self.online:addOptionWithData(name,name)end
    end
    for key,toggle in pairs(self.toggles or {})do
        -- Policy comes from the current State, not an older member Detail cache.
        toggle:setValue(own and primary.policy and primary.policy[key],false)
        toggle:setThemeEnabled(own==true)
    end
    self.ownerRespawn:setValue(own and primary.selfRespawn == true,false)
    self.ownerRespawn:setThemeEnabled(own and C.data.safehouseRespawnEnabled == true)
    self.ownerRespawn.tooltip=C.data.safehouseRespawnEnabled==false and tr('RespawnServerDisabled') or nil
    for _,button in ipairs({self.remove,self.rename,self.transfer,self.delete,self.invite})do button:setEnable(own==true)end
end
function W:refresh()
    if not self.whPagesCreated then return end
    for id,pane in pairs(self.pages) do pane:setVisible(id==self.page) end
    for id,button in pairs(self.navButtons or {}) do button.ymNavActive=id==self.page end
    local hasOwner=false;for _,r in ipairs(C.data.houses or {}) do if r.role=='owner' then hasOwner=true end end
    local primary=C.row(C.data.primary)
    local blocked=C.purchaseBlockReason()
    self.buy:setVisible(not hasOwner);self.buy:setEnable(blocked==nil)
    self.buy.tooltip=blocked and tr(blocked) or nil
    self.expand:setVisible(primary~=nil and primary.role=='owner')
    -- A paid relocation is available whenever there is a currently owned safehouse.
    self.redraw:setVisible(primary~=nil and primary.role=='owner')
    self.shrink:setVisible(primary~=nil and primary.role=='owner')
    local player=getSpecificPlayer(0)
    self.canReloadRoomTags=isClient() and player and player.getAccessLevel
        and tostring(player:getAccessLevel()):lower()=='admin' or false
    self.reloadRoomTags:setVisible(self.canReloadRoomTags)
    self.reloadRoomTags.tooltip=C.roomTagsStatus or tr('RoomTagsReloadHint')
    self:refreshJoined()
    local selected=self.selected;self:refreshManage()
    if self.page=='manage' and self.selected and self.selected~=selected then C.send('Detail',{houseId=self.selected})end
    self:refreshJoinedDetails();self.mapCanvas:invalidate()
end
function W:onSection(section)
    self.page=section;self:refreshManage()
    if section=='manage' and self.selected then C.send('Detail',{houseId=self.selected})end
    if section=='map' then self.mapCanvas:invalidate()end
end
function W:setPage(page)
    self:selectSection(page);self:refresh()
end
function W:showJoinedDetails(id)
    local row=C.row(id);if not row then return end
    if self.joinedModal then Layer.Close(self.joinedModal)end
    local u=self.scale;local core=getCore()
    local modal=P.CreateModal((core:getScreenWidth()-760*u)/2,(core:getScreenHeight()-420*u)/2,760*u,420*u,{title=tr('JoinedDetailsTitle')})
    modal.whScale=u;modal.houseId=id;modal:initialise();modal:instantiate();self.joinedModal=modal
    local window=self
    function modal:render()
        local r=C.details[self.houseId] or C.row(self.houseId)
        if not r then return end
        text(self,r.name,20,64,720,colors.Action,24)
        text(self,tr('OwnerLabel')..': '..r.owner,20,99,720,nil,20)
        text(self,tr('BoundsLine',r.x,r.y,r.w,r.h,r.area),20,130,720,colors.TextMuted,19)
    end
    modal.members=add(modal,P.CreateList(px(modal,20),px(modal,166),px(modal,720),px(modal,128)))
    modal.members.whScale=u;modal.members.itemheight=px(modal,36)
    modal.members.doDrawItem=function(list,y,item)
        local r=C.details[id] or C.row(id)
        text(list,tr(r and item.item==r.owner and 'OwnerMemberRow' or 'MemberRow',item.item),10,y/u+7,700,nil,20)
        return y+px(list,36)
    end
    modal.inviteEntry=self:entry(modal,20,310,520,tr('InviteMemberHint'))
    modal.invite=self:button(modal,tr('Invite'),560,310,180,function()C.send('Invite',{houseId=id,target=modal.inviteEntry:getText()})end,'action')
    modal.closeDetails=self:button(modal,tr('CloseDetails'),560,370,180,function()
        Layer.Close(modal);if window.joinedModal==modal then window.joinedModal=nil end
        if window.page=='manage' and window.selected then C.send('Detail',{houseId=window.selected})else C.send('State')end
    end)
    self:refreshJoinedDetails();Layer.Open(modal,self);C.send('Detail',{houseId=id})
end
function W:refreshJoinedDetails()
    local modal=self.joinedModal;if not modal then return end
    local current=C.row(modal.houseId)
    if not current then Layer.Close(modal);self.joinedModal=nil;return end
    local r=C.details[modal.houseId] or current
    modal.members:clear()
    for _,name in ipairs(r and r.players or {})do modal.members:addItem(name,name)end
    local invite=r and r.role=='member' and r.policy and r.policy.membersInvite==true
    modal.inviteEntry:setVisible(invite==true);modal.invite:setVisible(invite==true)
end
function W:selectArea(mode)
    local player=getSpecificPlayer(0)
    local row=C.row(C.data.primary)
    -- State already contains the authoritative native SafeHouse rectangle.
    -- Do not require the client-side SafeHouse object to be present/lookupable.
    local oldBounds=C.safehouseBounds(row)
    if not oldBounds then
        -- Compatibility fallback for a legacy client snapshot without bounds.
        local native=S.ClientAPI.PlayerSafehouse(player)
        if native then oldBounds=C.safehouseBounds(S.ClientAPI.SafehouseBounds(native)) end
    end
    if mode=='buy' and oldBounds then mode='expand' end
    if mode~='buy' and not oldBounds then
        C.message=tr('SafehouseBoundsUnavailable')
        C.refresh()
        return false
    end
    local context={player=player,primitives=P,theme=MarketTheme,modalLayer=Layer,text=tr,actions={Send=function(command,args,onResult)
        args.houseId=row and row.id or nil
        return C.send(command,args,onResult)
    end}}
    return Selector.Open(context,self,mode,oldBounds,S.Config.SAFEHOUSE_TILE_PRICE)
end
function W:onClose()
    self:stopDrag();Layer.CloseOwner(self);C.send('Close')
    self.joinedModal=nil
    if C.window==self then C.window=nil end
end
function W:close()
    Base.close(self)
end
function W:prerender()
    local blocked=C.purchaseBlockReason()
    self.feedback=blocked and tr(blocked) or C.syncMessage() or C.message or tr(C.data.engine==false and 'EngineAdvancedMissing' or 'RenewalHint')
    Base.prerender(self)
end
return W
