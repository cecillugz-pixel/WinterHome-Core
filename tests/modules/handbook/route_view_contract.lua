local messages,receiver={},nil
local clock=10000
local function inherit(class,name)
    return setmetatable({Type=name},{__index=class})
end
ISPanel={}
function ISPanel:derive(name) return inherit(self,name) end
function ISPanel:new(x,y,w,h)
    return setmetatable({x=x,y=y,width=w,height=h,offset=0,draws={},hits={},documents={},children={},visible=true},{__index=self})
end
function ISPanel:initialise() end
function ISPanel:instantiate() end
function ISPanel:createChildren() end
function ISPanel:setWantMouseEvents() end
function ISPanel:addChild(o) self.children[#self.children+1]=o end
function ISPanel:setY(y) self.y=y end
function ISPanel:setHeight(h) assert(h>0);self.height=h end
function ISPanel:setVisible(v) self.visible=v end
function ISPanel:limit() return math.max(0,(self.contentHeight or 0)-self.height) end
function ISPanel:positionRichText() end
function ISPanel:clearRichText() self.documents={} end
function ISPanel:prerender() end
function ISPanel:getMouseX() return 0 end
function ISPanel:getMouseY() return 0 end
function ISPanel:drawRect(x,y,w,h) assert(w>=0 and h>=0) end
function ISPanel:drawRectBorder(x,y,w,h) assert(w>=0 and h>=0) end
function ISPanel:setDisplayBackground() end
function ISPanel:isMouseOver() return false end
function ISPanel:getIsVisible() return self.visible end
function ISPanel:addToUIManager() end
function ISPanel:removeFromUIManager() end
function ISPanel:onMouseUpOutside() end
ISButton=ISPanel:derive('Button')
function ISButton:new(x,y,w,h) return ISPanel.new(self,x,y,w,h) end
UIFont={Small=1,Medium=2,Large=3}
local colors={Action={},Text={},TextMuted={},TextWeak={},Success={},Danger={}}
local Style={colors=colors}
function Style.unit(owner) return owner.scale end
function Style.px(n,s) return math.max(1,math.floor(n*s+.5)) end
function Style.width(s,font,size) return (utf8.len(tostring(s)) or #tostring(s))*size*.58 end
function Style.fit(s,font,size,w) return tostring(s) end
function Style.wrap(s,font,size,w)
    local out,cur={},''
    for _,c in utf8.codes(tostring(s)) do
        local ch=utf8.char(c)
        if #cur>0 and Style.width(cur..ch,font,size)>w then out[#out+1]=cur;cur='' end
        cur=cur..ch
    end
    if #cur>0 then out[#out+1]=cur end
    return out
end
function Style.text() end
function Style.cover() end
function Style.shellMetrics(u) return {CloseMargin=Style.px(10,u),CloseSize=Style.px(35,u)} end
local Journal={Base=ISPanel:derive('Base'),Scroll=ISPanel:derive('Scroll')}
function Journal.Base:px(n) return Style.px(n,self.unit) end
function Journal.Base:stopDrag() end
function Journal.caption(p,s,x,y,size,color,w,font) p.draws[#p.draws+1]={kind='text',text=s,x=x,y=y} end
function Journal.lines(p,s,x,y,size,color,w,font)
    for _,line in ipairs(Style.wrap(s,font,size*p.unit,w)) do Journal.caption(p,line,x,y,size,color,w,font);y=y+math.ceil((size+6)*p.unit) end
    return y
end
function Journal.art(p,name,x,y,w,h,alpha) p.draws[#p.draws+1]={kind='image',texture=name,x=x,y=y,w=w,h=h} end
function Journal.hit(p,url,x,y,w,h) p.hits[#p.hits+1]={url=url,x1=x,x2=x+w,y1=y,y2=y+h} end
MAC_ActivityWindow=ISPanel:derive('Activity')
function MAC_ActivityWindow:px(x) return math.floor(x*self.scale+.5) end
function MAC_ActivityWindow:contentY(y) return math.floor(self.bodyOffset+y*self.scale+.5) end
function MAC_ActivityWindow:sz(v) return Style.px(v,self.scale) end
MewrenActivityClient={}
local scale=1
function getText(k) return k end
function getTimestampMs() clock=clock+1000;return clock end
function getSpecificPlayer() return {} end
function getCore() return {getScreenWidth=function() return 1920 end,getScreenHeight=function() return 1080 end} end
local modules={
 ['MewrenActivity/MAC_Transport']={registerClient=function(_,fn)receiver=fn end,send=function(_,_,kind,args)messages[#messages+1]={kind=kind,args=args}end},
 ['MewrenActivity/Mainline/MML_Core']={MODULE='MewrenMainline'},
 ['MewrenActivity/MAC_TaskNotifications']={register=function()end,update=function()end,hasRewards=function()return false end},
 ['MewrenActivity/Mainline/MML_JournalStyle']=Style,
 ['MewrenActivity/MAC_TaskJournal']=Journal,
 ['MewrenActivity/MAC_UITheme']={Texture=function()return {}end,DrawTexture=function()end},
 ['MewrenUI/ResolutionScale']={fit=function()return scale end},
 ['MewrenActivity/MAC_Client']={}
}
function require(name) assert(modules[name],name);return modules[name] end
local client=dofile(CLIENT_PATH)
modules['MewrenActivity/Mainline/MML_Client']=client
dofile(WINDOW_PATH)
local function sendState(st) receiver('MewrenMainline','status',st) end
local function hasHit(p,url)
    for _,h in ipairs(p.hits) do if h.url==url then return true end end
    return false
end
local function countIcons(p)
    local n=0;for _,d in ipairs(p.draws) do if d.kind=='rewardIcon' then n=n+1 end end;return n
end
local function assertBounds(p)
    for _,d in ipairs(p.draws) do
        if d.w then assert(d.x>=0 and d.w>0 and d.x+d.w<=p.contentWidth+1, 'horizontal clip '..d.kind) end
    end
    for _,h in ipairs(p.hits) do assert(h.x1>=0 and h.x2<=p.contentWidth+1 and h.y1>=0 and h.y2<=p.contentHeight+1,'hit bounds') end
end
local checks=0
for _,sc in ipairs({.70,1,1.30}) do
    scale=sc
    local owner=MAC_TasksWindow:new();owner:createChildren()
    local v=owner.mainlineView
    sendState(FIXTURE)
    assert(v.totalTasks==60 and v.totalDone==1)
    assert(v.selected=='task:hb_01_02')
    assert(#v.list.hits==2) -- current chapter and one legacy record
    for i=2,#FIXTURE.chapters do
        local url='mainline://chapter/'..FIXTURE.chapters[i].id
        assert(not hasHit(v.list,url))
        v:action(url)
        assert(v.selected=='task:hb_01_02')
    end
    assert(not hasHit(v.controls,'mainline://claim/hb_01_02'))
    assert(countIcons(v.reward)==3)
    assert(v.heading:limit()==0,"three rows must fit without scrolling")
    local pre=#messages
    for _,ch in ipairs(FIXTURE.chapters) do
        local available,status=ch.available,ch.status
        -- Exercise all layouts by simulating a completed chapter in the fixture.
        ch.available=true;ch.status='completed';v:rebuild()
        local positions={}
        for i,h in ipairs(v.list.hits) do positions[i]=h.y1 end
        assert(hasHit(v.list,'mainline://chapter/'..ch.id))
        v:action('mainline://chapter/'..ch.id)
        assert(v.displayChapter==ch)
        for i,h in ipairs(v.list.hits) do
            assert(h.y1==positions[i])
            if h.url:match('^mainline://chapter/') then assert(h.y2-h.y1==v:px(45)) end
        end
        ch.available=available;ch.status=status;v:rebuild()
        local n=0
        for _,task in ipairs(ch.tasks) do n=n+#task.rewards end
        assert(countIcons(v.heading)==n)
        for _,task in ipairs(ch.tasks) do
            assert(hasHit(v.heading,'mainline://select/task:'..task.id))
            v:action('mainline://select/task:'..task.id)
            assert(countIcons(v.reward)==#task.rewards)
            assert(v.document.y+v.document.height<=v.reward.y+1)
            assert(v.reward.y+v.reward.height<=v.controls.y)
            assertBounds(v.list);assertBounds(v.heading);assertBounds(v.document);assertBounds(v.reward);assertBounds(v.controls)
            if not ch.available or task.status=='locked' then assert(#v.controls.hits==0) end
            checks=checks+1
        end
    end
    assert(#messages==pre,'navigation must not request data')
    v:action('mainline://chapter/ch_01')
    v:action('mainline://select/legacy:old1')
    assert(hasHit(v.controls,'mainline://recheck_legacy/old1'))
    v:action('mainline://recheck_legacy/old1')
    assert(messages[#messages].kind=='recheck_legacy' and messages[#messages].args.legacyId=='old1')
    v:action('mainline://select/task:hb_01_02')
    receiver('MewrenMainline','progress',{taskId='hb_01_02',progress=10,target=10,completed=true})
    assert(hasHit(v.controls,'mainline://claim/hb_01_02'))
    v:action('mainline://claim/hb_01_02')
    assert(messages[#messages].kind=='claim' and messages[#messages].args.taskId=='hb_01_02')
    local t=FIXTURE.chapters[1].tasks[2]
    t.status='active';t.claimable=false;t.progress=0;t.canSubmit=true
    v:rebuild()
    assert(hasHit(v.document,'mainline://submit/hb_01_02'))
    v:action('mainline://submit/hb_01_02');assert(messages[#messages].kind=='submit')
    t.canSubmit=false;t.canConfirm=true;v:rebuild()
    assert(hasHit(v.document,'mainline://confirm/hb_01_02'))
    v:action('mainline://confirm/hb_01_02');assert(messages[#messages].kind=='confirm')
    t.canConfirm=false;v:rebuild()
    owner:prerender();v:prerender();v.list:prerender();owner:close()
end
print('PASS: '..checks..' task selections, three scales, reward previews, navigation, legacy recheck, submit, confirm, progress and claim')
