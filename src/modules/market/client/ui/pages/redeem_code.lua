-- Redeem pages use the unchanged market shell, palette and standard controls.
if isServer and isServer() and not (isClient and isClient()) then return end
require "ISUI/ISPanel"
require "MewrenTrading/ui/page_registry"
require "MewrenTrading/ui/primitives"
require "MewrenTrading/ui/theme"
require "MewrenTrading/redeem_rules"
local T,P,R=YeseMarket.UITheme,YeseMarket.UIPrimitives,YeseMarket.RedeemRules
local Registry=YeseMarket.UIPageRegistry
local function tr(k,...) return getText("IGUI_YeseMarket_"..k,...) end
local function add(host,obj) obj:initialise();obj:instantiate();host:addChild(obj);return obj end
local function bounds(w,x,y,ww,hh) T.setBounds(w,math.floor(x),math.floor(y),math.max(1,math.floor(ww)),math.max(1,math.floor(hh))) end
local function label(host,s,x,y,w,c,font)
    c=c or T.Colors.Text;font=font or UIFont.Small
    host:drawText(P.FitText(tostring(s or ""),font,math.max(1,w)),x,y,c.r,c.g,c.b,c.a or 1,font)
end
local function button(host,k,fn,primary,target)
    return add(host,P.CreateButton(0,0,1,34,tr(k),target or host,fn,primary and "action" or "muted"))
end
local function field(host,s,multi,n)
    return add(host,P.CreateTextEntry(0,0,1,s or "",{height=34,multipleLine=multi==true,maxLines=multi and 50 or nil,maxTextLength=n or 128}))
end
local function value(f) return tostring(f and f:getText() or ""):match("^%s*(.-)%s*$") end
local function millis() return getTimestampMs and getTimestampMs() or 0 end
local function token() return YeseMarket.NewMarketRequestToken() end
local function clock(t,empty) return t and t>0 and R.ClockText(t) or tr(empty or "RedeemNoLimit") end
local function itemName(id) return YeseMarket.ItemDisplayName and YeseMarket.ItemDisplayName(id,id) or id end
local function setEditable(w,v) w:setEditable(v) end
local function timebase(state)
    if state and state.serverNow then return state.serverNow+math.max(0,math.floor((millis()-(state.receivedAt or millis()))/1000)) end
    return (getTimestamp and getTimestamp()) or 0
end
local modes={"shared","bound","unique"}
local modeKeys={shared="RedeemModeShared",bound="RedeemModeBound",unique="RedeemModeUnique"}
local function rowPaint(list,y,entry,title,subtitle)
    local width=list.width-22
    if list.selected==entry.index then
        T.DrawRoundedSurface(list,3,y+2,width+16,list.itemheight-4,{fill=T.Colors.Selection,borderVisible=false})
    end
    label(list,title,10,y+7,width,T.Colors.Text)
    label(list,subtitle,10,y+29,width,T.Colors.TextMuted)
    return y+list.itemheight
end
local Player=ISPanel:derive("MewrenMarketRedeem")
function Player:new(context)
    local o=ISPanel.new(self,0,0,1,1);o.context=context;o.background=false;o.border=false;return o
end
function Player:initialise()
    ISPanel.initialise(self)
    self.code=field(self,"",false,48)
    self.submit=button(self,"RedeemAction",function(host) host:redeem() end,true)
    self.pending=button(self,"RedeemOpenPending",function(host) host.context.shell:setPage("pending") end)
    self.code.onTextChangeFunction=function() self.rewardText=nil end
end
function Player:redeem()
    if self.awaiting and millis()-self.sentAt<12000 then return end
    local code=value(self.code)
    if not R.CodeKey(code) then self.message=tr("RedeemEnterCode");self.success=false;return end
    local request=self.awaiting and self.request or {code=code,token=token()}
    self.awaiting=request.token;self.request=request;self.sentAt=millis()
    self.message=tr("RedeemWorking");self.success=false;self.rewardText=nil
    -- Register pending before sending: SP can synchronously reply during Send.
    if self.context.actions.Send("RedeemCode",request)==false then self.awaiting=nil;self.message=tr("RedeemSendFailed") end
    self:refresh()
end
function Player:refresh()
    local r=YeseMarket.RedeemResult
    if not self.awaiting or not r or r.token~=self.awaiting then return end
    self.awaiting=nil;self.success=r.ok==true;self.message=tr(r.key or "RedeemDeliveryFailed")
    if self.success then
        local reward={}
        if (r.coins or 0)>0 then reward[#reward+1]=tr("RedeemCoins",r.coins) end
        if (r.mew or 0)>0 then reward[#reward+1]=tr("RedeemMew",r.mew) end
        for _,row in ipairs(r.items or {}) do reward[#reward+1]=itemName(row.item)..getText("IGUI_WinterHome0844_4d4655d116f7")..tostring(row.amount) end
        self.code:setText("");self.rewardText=table.concat(reward,"  /  ")
    end
end
function Player:activate() self.active=true;self:setVisible(true);self:refresh() end
function Player:deactivate() self.active=false;self:setVisible(false) end
function Player:relayout(rect)
    bounds(self,rect.x,rect.y,rect.w or rect.width,rect.h or rect.height)
    local w=math.min(590,self.width-32);local x=math.floor((self.width-w)/2)
    local y=math.max(80,math.floor((self.height-290)/2))
    self.boxX,self.boxY,self.boxW=x,y,w
    bounds(self.code,x,y+54,w,36);bounds(self.submit,x,y+104,w,34)
    bounds(self.pending,x,y+230,w,34)
end
function Player:prerender()
    self:refresh();if not self.boxX then return end
    T.DrawPageHeading(self,tr("NavRedeemCode"),{width=self.width-16})
    T.DrawPageNote(self,tr("RedeemPlayerIntro"),{width=self.width-16})
    local x,y,w=self.boxX,self.boxY,self.boxW
    T.DrawRoundedSurface(self,x-12,y-12,w+24,290,{fill=T.Colors.Panel,border=T.Colors.BorderSoft})
    label(self,tr("RedeemInputLabel"),x,y+22,w,T.Colors.TextMuted)
    local waiting=self.awaiting and millis()-self.sentAt<12000
    self.submit:setEnable(not waiting);setEditable(self.code,not self.awaiting)
    self.submit:setTitle(tr(self.awaiting and not waiting and "RedeemRetry" or "RedeemAction"))
    label(self,self.awaiting and not waiting and tr("RedeemTimeout") or self.message or "",x,y+155,w,self.success and T.Colors.Success or T.Colors.Action)
    label(self,self.rewardText or tr("RedeemPlayerHint"),x,y+186,w,T.Colors.TextMuted)
end

local Admin=ISPanel:derive("MewrenMarketRedeemAdmin")
function Admin:new(context)
    local o=ISPanel.new(self,0,0,1,1);o.context=context;o.background=false;o.border=false
    o.tab="codes";o.page=1;o.recordPage=1;o.mode="shared";o.snapshot={codes={},templates={},records={}}
    o.itemRewards={};o.itemResults={};o.advanced=false;o.selected=nil;return o
end
function Admin:combo(host,options,callback)
    local c=add(host,P.CreateComboBox(0,0,1,self,callback,{}))
    for _,option in ipairs(options) do c:addOption(tr(option)) end
    c.selected=1;return c
end
function Admin:initialise()
    ISPanel.initialise(self)
    self.tabs={}
    for _,name in ipairs({"codes","templates","records"}) do
        local tab=name
        self.tabs[tab]=button(self,"RedeemTab_"..tab,function(host) host:setTab(tab) end)
    end
    self.query=field(self,"",false,96)
    self.search=button(self,"RedeemSearch",function(host) host.page=1;host.recordPage=1;host:request() end)
    self.query:setTooltip(tr("RedeemFilterHint"))
    self.list=add(self,P.CreateList(0,0,1,1));self.list.itemheight=55
    local owner=self
    self.list.doDrawItem=function(list,y,entry) return owner:drawListRow(list,y,entry) end
    self.list:setOnMouseDownFunction(self,function(host,row) host:select(row) end)
    self.previous=button(self,"RedeemPrevious",function(host) host:turnPage(-1) end)
    self.next=button(self,"RedeemNext",function(host) host:turnPage(1) end)
    self.pause=button(self,"RedeemPause",function(host) host:changeStatus(false) end)
    self.revoke=button(self,"RedeemRevoke",function(host) host:changeStatus(true) end)
    self.clone=button(self,"RedeemClone",function(host) host:cloneSelected() end)
    self.codeOutput=field(self,"",true,4096);self.codeOutput:setTooltip(tr("RedeemCopyHint"))
    self.new=button(self,"RedeemNewDraft",function(host) host:newDraft() end)
    self.reload=button(self,"RedeemRefresh",function(host) host:request() end)
    self.bodyView=add(self,ISPanel:new(0,0,1,1));self.bodyView.background=false;self.bodyView.border=false
    self.bodyView:setScrollChildren(true)
    self.body=add(self.bodyView,ISPanel:new(0,0,1,1));self.body.background=false;self.body.border=false
    self.body.prerender=function(body)
        for _,r in ipairs(owner.labels or {}) do label(body,r.text,r.x,r.y,r.w,r.color or T.Colors.TextMuted,r.font) end
    end
    self.bodyView.prerender=function(view) view:setStencilRect(0,0,view.width,view.height) end
    self.bodyView.render=function(view) view:clearStencilRect() end
    self.bodyView.onMouseWheel=function(view,delta)
        local limit=math.max(0,view:getScrollHeight()-view.height)
        view:setYScroll(math.max(-limit,math.min(0,view:getYScroll()-delta*54)));return true
    end
    self.body.onMouseWheel=function(_,delta) return owner.bodyView:onMouseWheel(delta) end
    self.scroll=P.AttachVerticalScroll(self.bodyView,{})
    self.inputs={}
    for _,key in ipairs({"name","manual","targetAccount","count","maxUses","perAccount","starts","expires","coins","mew","randomDraws","itemQuery","itemId","itemAmount","itemWeight"}) do
        self.inputs[key]=field(self.body,"",false,(key=="name" or key=="targetAccount") and 64 or 128)
    end
    self.inputs.name:setMaxTextLength(64);self.inputs.targetAccount:setMaxTextLength(64);self.inputs.manual:setMaxTextLength(48)
    self.inputs.starts:setMaxTextLength(16);self.inputs.expires:setMaxTextLength(16)
    self.inputs.targetAccount:setTooltip(tr("RedeemTargetHelp"));self.inputs.manual:setTooltip(tr("RedeemManualHelp"))
    self.inputs.starts:setTooltip(tr("RedeemTimeHelp"));self.inputs.expires:setTooltip(tr("RedeemTimeHelp"))
    self.modeCombo=self:combo(self.body,{"RedeemModeShared","RedeemModeBound","RedeemModeUnique"},function(host,combo)
        host.mode=modes[combo.selected] or "shared";if host.mode=="shared" then host.inputs.maxUses:setText("0");host.inputs.perAccount:setText("1") end;host:updateMode()
    end)
    self.advancedButton=button(self.body,"RedeemAdvancedShow",function(host) host.advanced=not host.advanced;host:layoutBody() end,false,self)
    self.day=button(self.body,"RedeemDay",function(host) host:setExpiry(1) end,false,self)
    self.week=button(self.body,"RedeemWeek",function(host) host:setExpiry(7) end,false,self)
    self.unlimited=button(self.body,"RedeemUnlimitedTime",function(host) host.inputs.expires:setText("") end,false,self)
    self.itemSearch=button(self.body,"RedeemSearchItem",function(host) host:findItems() end,false,self)
    self.found=add(self.body,P.CreateList(0,0,1,1));self.found.itemheight=34
    self.found:setOnMouseDownFunction(self,function(host,row)
        if row then host.inputs.itemId:setText(row.type);host.note=tr("RedeemItemSelected",row.display) end
    end)
    self.found.doDrawItem=function(list,y,entry)
        if list.selected==entry.index then T.DrawRoundedSurface(list,3,y+2,list.width-20,list.itemheight-4,{fill=T.Colors.Selection,borderVisible=false}) end
        label(list,entry.text,8,y+8,list.width-26,T.Colors.Text);return y+list.itemheight
    end
    self.poolCombo=self:combo(self.body,{"RedeemFixedItem","RedeemRandomItem"},function(host) host:layoutBody() end)
    self.inputs.itemWeight:setTooltip(tr("RedeemWeightHelp"))
    self.addItem=button(self.body,"RedeemAddItem",function(host) host:addRewardItem() end,false,self)
    self.removeItem=button(self.body,"RedeemRemoveItem",function(host) host:removeRewardItem() end,false,self)
    self.rewardsList=add(self.body,P.CreateList(0,0,1,1));self.rewardsList.itemheight=42
    self.rewardsList.doDrawItem=function(list,y,entry)
        local r=entry.item
        if list.selected==entry.index then T.DrawRoundedSurface(list,3,y+2,list.width-20,list.itemheight-4,{fill=T.Colors.Selection,borderVisible=false}) end
        label(list,(r.pool=="random" and tr("RedeemRandomShort") or tr("RedeemFixedShort")).."  "..itemName(r.item)..getText("IGUI_WinterHome0844_4d4655d116f7")..r.amount,8,y+5,list.width-26,T.Colors.Text)
        label(list,r.pool=="random" and tr("RedeemWeightValue",r.weight) or r.item,8,y+23,list.width-26,T.Colors.TextMuted)
        return y+list.itemheight
    end
    self.create=button(self,"RedeemCreate",function(host) host:createBatch() end,true,self)
    self.saveTemplate=button(self,"RedeemSaveTemplate",function(host) host:saveTemplate() end,false,self)
    self:newDraft(true)
end
function Admin:newDraft(initial)
    self.mode="shared";self.modeCombo.selected=1;self.advanced=false;self.templateName=""
    local defaults={name="",manual="",targetAccount="",count="1",maxUses="0",perAccount="1",starts="",expires=R.ClockText(timebase(self.snapshot)+7*86400),coins="0",mew="0",randomDraws="0",itemQuery="",itemId="",itemAmount="1",itemWeight="1"}
    for k,v in pairs(defaults) do self.inputs[k]:setText(v) end
    self.poolCombo.selected=1;self.itemRewards={};self.itemResults={};self:rebuildRewards();self.found:clear()
    if not initial then self.note=tr("RedeemDraftReady") end
    self:updateMode();self.bodyView:setYScroll(0)
end
function Admin:updateMode()
    if self.mode~="shared" then self.inputs.maxUses:setText("1");self.inputs.perAccount:setText("1");self.advanced=false end
    if self.mode~="bound" then self.inputs.targetAccount:setText("") end
    if self.mode~="unique" then self.inputs.count:setText("1") end
    self:layoutBody()
end
function Admin:setExpiry(days)
    local start=R.ParseCST(value(self.inputs.starts))
    self.inputs.expires:setText(R.ClockText(math.max(start or 0,timebase(self.snapshot))+days*86400))
end
function Admin:setTab(tab)
    self.tab=tab;self.selected=nil;self.armed=nil;self:rebuild();self:request()
end
function Admin:turnPage(delta)
    if self.tab=="records" then self.recordPage=math.max(1,self.recordPage+delta)
    else self.page=math.max(1,self.page+delta) end
    self.selected=nil;self.armed=nil;self:request()
end
function Admin:request()
    self.context.actions.Send("RequestRedeemAdmin",{page=self.page,recordPage=self.recordPage,query=value(self.query)})
end
function Admin:select(row)
    self.selected=row;self.armed=nil
    if self.tab=="codes" and row then self.codeOutput:setText(row.code or "");self.note=tr("RedeemSelectedHint")
    elseif self.tab=="templates" and row then self:loadRewards(row);self.note=tr("RedeemTemplateLoaded")
    elseif row then
        local lines={tr("RedeemRecordDetail",row.player or "",clock(row.timestamp)),row.code or "",tr("RedeemCoins",row.coins or 0).." / "..tr("RedeemMew",row.mew or 0)}
        for _,it in ipairs(row.items or {}) do lines[#lines+1]=itemName(it.item)..getText("IGUI_WinterHome0844_4d4655d116f7")..it.amount end
        self.codeOutput:setText(table.concat(lines,"\n"))
    end
end
function Admin:loadRewards(row)
    local coins,mew=0,0;self.itemRewards={}
    for _,r in ipairs(row.rewards or {}) do
        if r.kind=="coins" then coins=coins+r.amount elseif r.kind=="mew" then mew=mew+r.amount
        else self.itemRewards[#self.itemRewards+1]={kind="item",item=r.item,amount=r.amount,pool=r.pool,weight=r.weight or 1} end
    end
    self.inputs.coins:setText(tostring(coins));self.inputs.mew:setText(tostring(mew))
    self.inputs.randomDraws:setText(tostring(row.randomDraws or 0));self.templateName=row.name or ""
    if value(self.inputs.name)=="" then self.inputs.name:setText(row.name or "") end
    self:rebuildRewards();self:layoutBody()
end
function Admin:cloneSelected()
    if self.tab~="codes" or not self.selected then return end
    local row=self.selected;self:newDraft(true);self.inputs.name:setText(row.name or "");self:loadRewards(row)
    self.templateName=row.templateName or "";self.mode=row.mode or "shared"
    for i,m in ipairs(modes) do if m==self.mode then self.modeCombo.selected=i end end
    self.inputs.targetAccount:setText(row.targetAccount or "")
    self.inputs.starts:setText(R.ClockText(row.starts));self.inputs.expires:setText(R.ClockText(row.expires))
    self.inputs.maxUses:setText(tostring(row.maxUses or 0));self.inputs.perAccount:setText(tostring(row.perAccount or 1))
    self.advanced=self.mode=="shared" and ((row.maxUses or 0)>0 or (row.perAccount or 1)>1)
    self:updateMode();self.note=tr("RedeemLoadedPublished")
end
function Admin:findItems()
    local term=value(self.inputs.itemQuery):lower()
    if #term<2 then self.note=tr("RedeemSearchHint");return end
    local manager=getScriptManager and getScriptManager();local all=manager and manager:getAllItems()
    local rows={}
    if all then for i=0,all:size()-1 do
        local it=all:get(i);local id=it and tostring(it:getFullName()) or ""
        local name=id~="" and itemName(id) or ""
        if id~="" and (id:lower():find(term,1,true) or name:lower():find(term,1,true)) then
            rows[#rows+1]={type=id,display=name};if #rows>=50 then break end
        end
    end end
    self.itemResults=rows;self.found:clear()
    for _,r in ipairs(rows) do self.found:addItem(r.display.."  ["..r.type.."]",r) end
    self.note=tr("RedeemSearchCount",#rows);self:layoutBody()
end
function Admin:addRewardItem()
    local id=value(self.inputs.itemId);local qty=tonumber(value(self.inputs.itemAmount));local weight=tonumber(value(self.inputs.itemWeight))
    if not id:match("^[%w_]+%.[%w_]+$") or not R.Integer(qty,1,100) or not R.Integer(weight,1,10000) then self.note=tr("RedeemInvalidItem");return end
    if #self.itemRewards>=22 then self.note=tr("RedeemInvalidRewards");return end
    local pool=self.poolCombo.selected==2 and "random" or "fixed"
    self.itemRewards[#self.itemRewards+1]={kind="item",item=id,amount=qty,pool=pool,weight=weight}
    if pool=="random" and tonumber(value(self.inputs.randomDraws))==0 then self.inputs.randomDraws:setText("1") end
    self:rebuildRewards();self:layoutBody();self.note=tr("RedeemItemAdded")
end
function Admin:removeRewardItem()
    local n=self.rewardsList.selected
    if n and self.itemRewards[n] then table.remove(self.itemRewards,n);self:rebuildRewards();self:layoutBody() end
end
function Admin:rebuildRewards()
    self.rewardsList:clear()
    local random=false
    for _,r in ipairs(self.itemRewards) do
        local entry=self.rewardsList:addItem(r.item,r)
        entry.tooltip=itemName(r.item).."\n"..r.item..getText("IGUI_WinterHome0844_4d4655d116f7")..r.amount.."\n"..tr(r.pool=="random" and "RedeemRandomShort" or "RedeemFixedShort")
        if r.pool=="random" then random=true end
    end
    self.hasRandom=random
    if not random then self.inputs.randomDraws:setText("0") end
end
function Admin:readRewards()
    local coins,mew=tonumber(value(self.inputs.coins)),tonumber(value(self.inputs.mew))
    if not R.Integer(coins,0,200000000) or not R.Integer(mew,0,200000000) then return nil,"RedeemInvalidRewards" end
    local rows={}
    if coins>0 then rows[#rows+1]={kind="coins",item="",amount=coins,pool="fixed",weight=1} end
    if mew>0 then rows[#rows+1]={kind="mew",item="",amount=mew,pool="fixed",weight=1} end
    for _,r in ipairs(self.itemRewards) do rows[#rows+1]={kind=r.kind,item=r.item,amount=r.amount,pool=r.pool,weight=r.weight} end
    local draws=tonumber(value(self.inputs.randomDraws))
    if #rows<1 or #rows>24 or not R.Integer(draws,self.hasRandom and 1 or 0,self.hasRandom and 5 or 0) then return nil,"RedeemInvalidRewards" end
    return rows,nil,draws
end
function Admin:formArgs()
    local rows,why,draws=self:readRewards();if not rows then return nil,why end
    local name=value(self.inputs.name)
    if name=="" or #name>64 then return nil,"RedeemInvalidName" end
    local target=self.mode=="bound" and value(self.inputs.targetAccount) or ""
    if self.mode=="bound" and target=="" then return nil,"RedeemInvalidTarget" end
    local starts,expires=value(self.inputs.starts),value(self.inputs.expires)
    local s,e=R.ParseCST(starts),R.ParseCST(expires)
    if s==nil or e==nil or (e>0 and (e<=timebase(self.snapshot) or (s>0 and s>=e))) then return nil,"RedeemInvalidTime" end
    local count=self.mode=="unique" and tonumber(value(self.inputs.count)) or 1
    local maxUses=self.mode=="shared" and tonumber(value(self.inputs.maxUses)) or 1
    local perAccount=self.mode=="shared" and tonumber(value(self.inputs.perAccount)) or 1
    local manual=value(self.inputs.manual)
    if not R.Integer(count,1,50) or not R.Integer(maxUses,0,1000000) or not R.Integer(perAccount,1,100)
        or (manual~="" and (not R.CodeKey(manual) or count~=1)) then return nil,"RedeemInvalidLimits" end
    return {name=name,manual=manual,count=count,maxUses=maxUses,perAccount=perAccount,targetAccount=target,
        starts=starts,expires=expires,randomDraws=draws,rewards=rows,mode=self.mode,templateName=self.templateName or ""}
end
function Admin:send(cmd,args)
    if self.pending then return end
    args.token=token();args.page=self.page;args.recordPage=self.recordPage;args.query=value(self.query)
    self.pending=args.token;self.pendingCommand=cmd;self.pendingArgs=args;self.sentAt=millis();self.note=tr("RedeemWorking")
    if self.context.actions.Send(cmd,args)==false then self.pending=nil;self.note=tr("RedeemSendFailed") end
    self:refresh()
end
function Admin:createBatch()
    if self.pending then
        if millis()-self.sentAt>=12000 then self.sentAt=millis();self.context.actions.Send(self.pendingCommand,self.pendingArgs);self:refresh() end
        return
    end
    local args,why=self:formArgs();if not args then self.note=tr(why);return end
    self.page=1;self.recordPage=1;self.query:setText("");self:send("CreateRedeemBatch",args)
end
function Admin:saveTemplate()
    local rows,why,draws=self:readRewards();local name=value(self.inputs.name)
    if not rows or name=="" then self.note=tr(why or "RedeemInvalidName");return end
    self:send("SaveRedeemTemplate",{name=name,rewards=rows,randomDraws=draws})
end
function Admin:changeStatus(revoke)
    if self.tab~="codes" or not self.selected or self.selected.revoked then return end
    local key=(revoke and "revoke:" or "status:")..self.selected.id
    if self.armed~=key then self.armed=key;self.note=tr(revoke and "RedeemConfirmRevoke" or "RedeemConfirmStatus");return end
    self.armed=nil;self:send("SetRedeemStatus",{id=self.selected.id,enabled=revoke and false or not self.selected.enabled,revoke=revoke})
end
function Admin:status(row)
    if row.revoked then return tr("RedeemStatusRevoked") end
    if not row.enabled then return tr("RedeemStatusPaused") end
    local t=timebase(self.snapshot)
    if (row.expires or 0)>0 and t>=row.expires then return tr("RedeemStatusExpired") end
    if (row.starts or 0)>t then return tr("RedeemStatusWaiting") end
    if (row.maxUses or 0)>0 and (row.used or 0)>=row.maxUses then return tr("RedeemStatusExhausted") end
    return tr("RedeemStatusActive")
end
function Admin:drawListRow(list,y,entry)
    local r=entry.item
    if self.tab=="codes" then return rowPaint(list,y,entry,r.name or r.code,self:status(r)..getText("IGUI_MewrenActivity_RewardSeparator")..tr(modeKeys[r.mode] or "RedeemModeShared")..getText("IGUI_MewrenActivity_RewardSeparator")..tostring(r.used or 0).."/"..((r.maxUses or 0)==0 and tr("RedeemNoLimit") or tostring(r.maxUses))) end
    if self.tab=="templates" then return rowPaint(list,y,entry,r.name,tr("RedeemTemplateRow",#(r.rewards or {}),r.randomDraws or 0)) end
    return rowPaint(list,y,entry,r.player..getText("IGUI_MewrenActivity_RewardSeparator")..(r.name or ""),clock(r.timestamp)..getText("IGUI_MewrenActivity_RewardSeparator")..r.code)
end
function Admin:rebuild()
    self.list:clear();self.list.selected=-1;local state=self.snapshot
    local rows=self.tab=="codes" and state.codes or self.tab=="templates" and state.templates or state.records
    local selectedId=self.selected and self.selected.id;self.selected=nil
    -- The render-time entry.index does not exist until vanilla prerender.
    for index,r in ipairs(rows or {}) do
        local e=self.list:addItem(r.name or r.code or "",r)
        if self.tab=="codes" then
            e.tooltip=r.code.."\n"..tr(modeKeys[r.mode] or "RedeemModeShared").."\n"..tr("RedeemTargetLabel")..": "..(type(r.targetAccount)=="string" and r.targetAccount~="" and r.targetAccount or tr("RedeemAllAccounts"))
                .."\n"..tr("RedeemStartsShort")..": "..clock(r.starts,"RedeemImmediate").."\n"..tr("RedeemExpiresShort")..": "..clock(r.expires)
                .."\n"..tr("RedeemPerAccount")..": "..tostring(r.perAccount or 1)
            for _,reward in ipairs(r.rewards or {}) do e.tooltip=e.tooltip.."\n"..(reward.kind=="item" and itemName(reward.item) or tr(reward.kind=="mew" and "RedeemMewLabel" or "RedeemCoinsLabel"))..getText("IGUI_WinterHome0844_4d4655d116f7")..reward.amount end
            if selectedId~=nil and selectedId==r.id then self.selected=r;self.list.selected=index end
        else e.tooltip=r.name or r.code end
    end
    local codes=self.tab=="codes"
    self.pause:setVisible(codes);self.revoke:setVisible(codes);self.clone:setVisible(codes)
    self.previous:setVisible(self.tab~="templates");self.next:setVisible(self.tab~="templates")
end
function Admin:refresh()
    local result=YeseMarket.RedeemResult
    if self.pending and result and result.token==self.pending then
        self.pending=nil;self.note=tr(result.key or "RedeemInvalid")
        if result.codes then self.codeOutput:setText(table.concat(result.codes,"\n")) end
    end
    local state=YeseMarket.RedeemAdminState
    if not state or state==self.lastSnapshot then return end
    self.lastSnapshot=state;self.snapshot=state;state.receivedAt=millis()
    self.page=state.page or 1;self.recordPage=state.recordPage or 1
    self:rebuild()
end
function Admin:activate() self.active=true;self:setVisible(true);self:refresh();self:request() end
function Admin:deactivate() self.active=false;self:setVisible(false);self.armed=nil end
function Admin:relayout(rect)
    bounds(self,rect.x,rect.y,rect.w or rect.width,rect.h or rect.height)
    local gap=14;local left=math.min(340,math.max(270,math.floor(self.width*.34)))
    self.leftWidth=left;local right=left+gap;local rw=self.width-right
    local bw=math.floor((left-12)/3)
    for i,name in ipairs({"codes","templates","records"}) do bounds(self.tabs[name],(i-1)*(bw+6),90,bw,34) end
    bounds(self.query,0,134,left-73,34);bounds(self.search,left-67,134,67,34)
    local listH=math.max(62,self.height-374)
    bounds(self.list,0,180,left,listH)
    local y=180+listH+8
    bounds(self.pause,0,y,68,34);bounds(self.revoke,74,y,84,34);bounds(self.clone,164,y,left-164,34)
    bounds(self.codeOutput,0,y+58,left,64)
    bounds(self.previous,0,self.height-34,(left-8)/2,34);bounds(self.next,(left+8)/2,self.height-34,(left-8)/2,34)
    self.copyLabelY=y+40
    bounds(self.new,right,90,(rw-8)/2,34);bounds(self.reload,right+(rw+8)/2,90,(rw-8)/2,34)
    bounds(self.bodyView,right,134,rw,math.max(70,self.height-182))
    bounds(self.create,right,self.height-34,(rw-8)/2,34);bounds(self.saveTemplate,right+(rw+8)/2,self.height-34,(rw-8)/2,34)
    self:layoutBody()
end
function Admin:layoutBody()
    if not self.bodyView or self.bodyView.width<=1 then return end
    local w=self.bodyView.width-25;local x=8;local full=w-16;local gap=12;local half=math.floor((full-gap)/2)
    local col=x+half+gap;local y=8;self.labels={}
    local function text(s,xx,yy,ww,color,font) self.labels[#self.labels+1]={text=s,x=xx,y=yy,w=ww,color=color,font=font} end
    local function control(key,lab,xx,yy,ww)
        text(tr(lab),xx,yy,ww);bounds(self.inputs[key],xx,yy+23,ww,34)
    end
    text(tr("RedeemDraftTitle"),x,y,full,T.Colors.Text,UIFont.Medium);y=y+31
    control("name","RedeemBatchName",x,y,full);y=y+69
    text(tr("RedeemTypeLabel"),x,y,full);bounds(self.modeCombo,x,y+23,full,34);y=y+66
    text(tr("RedeemModeHelp_"..self.mode),x,y,full,T.Colors.Action);y=y+29
    self.inputs.targetAccount:setVisible(self.mode=="bound");self.inputs.count:setVisible(self.mode=="unique")
    if self.mode=="bound" then control("targetAccount","RedeemTargetLabel",x,y,full);y=y+68
    elseif self.mode=="unique" then control("count","RedeemCount",x,y,full);y=y+68 end
    control("manual","RedeemManualCode",x,y,full);y=y+65
    text(tr("RedeemManualHelpShort"),x,y,full);y=y+28
    self.advancedButton:setVisible(self.mode=="shared")
    self.inputs.maxUses:setVisible(self.mode=="shared" and self.advanced);self.inputs.perAccount:setVisible(self.mode=="shared" and self.advanced)
    if self.mode=="shared" then
        self.advancedButton:setTitle(tr(self.advanced and "RedeemAdvancedHide" or "RedeemAdvancedShow"))
        bounds(self.advancedButton,x,y,full,34);y=y+44
        if self.advanced then
            control("maxUses","RedeemMaxUses",x,y,half);control("perAccount","RedeemPerAccount",col,y,half);y=y+68
        else text(tr("RedeemLimitsSummary",value(self.inputs.perAccount),value(self.inputs.maxUses)=="0" and tr("RedeemNoLimit") or value(self.inputs.maxUses)),x,y,full);y=y+27 end
    end
    text(tr("RedeemTimeSection"),x,y,full,T.Colors.Text,UIFont.Medium);y=y+31
    control("starts","RedeemStartsShort",x,y,half);control("expires","RedeemExpiresShort",col,y,half);y=y+67
    text(tr("RedeemTimeFormat"),x,y,full);y=y+25
    local third=(full-16)/3
    bounds(self.day,x,y,third,34);bounds(self.week,x+third+8,y,third,34);bounds(self.unlimited,x+2*third+16,y,third,34);y=y+47
    text(tr("RedeemRewardSection"),x,y,full,T.Colors.Text,UIFont.Medium);y=y+31
    control("coins","RedeemCoinsLabel",x,y,half);control("mew","RedeemMewLabel",col,y,half);y=y+69
    text(tr("RedeemItemSearchLabel"),x,y,full);bounds(self.inputs.itemQuery,x,y+23,full-81,34);bounds(self.itemSearch,x+full-73,y+23,73,34);y=y+67
    self.found:setVisible(#self.itemResults>0)
    if #self.itemResults>0 then bounds(self.found,x,y,full,104);y=y+114 end
    control("itemId","RedeemItemID",x,y,full);y=y+66
    text(tr("RedeemItemPool"),x,y,half);bounds(self.poolCombo,x,y+23,half,34)
    control("itemAmount","RedeemItemAmount",col,y,half);y=y+66
    self.inputs.itemWeight:setVisible(self.poolCombo.selected==2)
    if self.poolCombo.selected==2 then control("itemWeight","RedeemWeight",x,y,full);y=y+66 end
    bounds(self.addItem,x,y,half,34);bounds(self.removeItem,col,y,half,34);y=y+44
    bounds(self.rewardsList,x,y,full,126);y=y+138
    text(tr("RedeemItemsCount",#self.itemRewards),x,y,full);y=y+28
    self.inputs.randomDraws:setVisible(self.hasRandom)
    if self.hasRandom then
        control("randomDraws","RedeemDraws",x,y,full);y=y+66
        text(tr("RedeemRandomHelp"),x,y,full);y=y+28
    end
    text(tr("RedeemDeliveryHint"),x,y,full);y=y+30
    y=y+16
    bounds(self.body,0,0,w,math.max(y,self.bodyView.height));self.bodyView:setScrollHeight(self.body.height)
    self.bodyView:setYScroll(math.max(-math.max(0,self.body.height-self.bodyView.height),self.bodyView:getYScroll()))
    if self.scroll then self.scroll:refresh() end
end
function Admin:prerender()
    self:refresh();T.DrawPageHeading(self,tr("NavRedeemManagement"),{width=self.width-16})
    T.DrawPageNote(self,tr("RedeemAdminIntro"),{width=self.width-16})
    local waiting=self.pending and millis()-self.sentAt<12000
    label(self,self.pending and not waiting and tr("RedeemTimeoutAdmin") or self.note or tr("RedeemAdminHint"),8,65,self.width-16,T.Colors.Action)
    local row=self.tab=="codes" and self.selected or nil
    self.pause:setTitle(tr(row and row.enabled and "RedeemPause" or "RedeemEnable"))
    self.pause:setEnable(row~=nil and row.revoked~=true and not self.pending)
    self.revoke:setEnable(row~=nil and row.revoked~=true and not self.pending)
    self.clone:setEnable(row~=nil and not self.pending)
    self.new:setEnable(not self.pending)
    self.create:setEnable(not waiting);self.create:setTitle(tr(self.pending and not waiting and "RedeemRetry" or "RedeemCreate"))
    self.saveTemplate:setEnable(not self.pending)
    if self.leftWidth then
        label(self,tr("RedeemCopyLabel"),0,self.copyLabelY,self.leftWidth,T.Colors.TextMuted)
        local records=self.tab=="records";local page=records and self.recordPage or self.page
        local pages=records and (self.snapshot.recordPages or 1) or (self.snapshot.pages or 1)
        local total=records and (self.snapshot.recordTotal or 0) or (self.snapshot.total or 0)
        label(self,self.tab=="templates" and tr("RedeemTemplateHint") or tr("RedeemPageInfo",page,pages,total),0,self.height-56,self.leftWidth,T.Colors.TextMuted)
        self.previous:setEnable(page>1);self.next:setEnable(page<pages)
    end
end
Registry.Register("redeem",function(context) local p=Player:new(context);p:initialise();return p end)
Registry.Register("redeemManage",function(context) local p=Admin:new(context);p:initialise();return p end)
return {Player=Player,Admin=Admin}
