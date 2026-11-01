local C=require "MewrenActivity/Mainline/MML_Core"
local B=require "MewrenActivity/Events/MACE_Behavior"
local Native=require "MewrenActivity/MAC_Conditions"
local O={}
local function check(ok,path,message) if not ok then error(path..": "..message,0) end end
local function label(v) return type(v)=="string" and #v>0 and #v<=240 end
local function item(v) return type(v)=="string" and #v<=240 and v:match("^[%w_]+%.[%w_]+$") end
local function fieldMap(map,path)
    check(type(map)=="table",path,"object required")
    local n=0
    for field,key in pairs(map) do
        n=n+1;check(C.id(field) and C.id(key),path,"invalid binding")
    end
    check(n>0 and n<=8,path,"1..8 bindings required")
end
function O.validate(root,path)
    local keys={}
    local function walk(c,p,depth,optional)
        check(type(c)=="table" and depth<=4,p,"invalid condition/depth")
        local list,groups,need=nil,0,nil
        for _,kind in ipairs({"all","any","atLeast"}) do if c[kind]~=nil then
            groups=groups+1
            if kind=="atLeast" then
                check(type(c.atLeast)=="table",p,"invalid atLeast")
                list=c.atLeast.conditions;need=c.atLeast.count
            else list=c[kind] end
        end end
        if groups>0 then
            check(groups==1 and c.type==nil and type(list)=="table" and #list>=1 and #list<=8,p,"one group of 1..8 required")
            if c.atLeast then check(C.integer(need,1,#list),p,"invalid atLeast count") end
            for i,part in ipairs(list) do walk(part,p.."["..i.."]",depth+1,optional or not c.all) end
            return
        end
        check(C.id(c.key) and not keys[c.key],p..".key","unique stable key required");keys[c.key]=true
        check(label(c.label),p..".label","Chinese label required")
        c.amount=c.amount or 1;check(C.integer(c.amount,1,10000000),p..".amount","positive integer required")
        local t=c.type
        check(Native.types[t] or B.types[t] or C.eventTypes[t] or t=="MAINLINE_START" or t=="KILL_ZOMBIE" or t=="TURN_IN_ITEM",p..".type","unsupported type")
        if B.types[t] then B.validate(c,p,check) end
        if t=="TURN_IN_ITEM" or t=="ITEM_COUNT" then
            local forms=(c.item and 1 or 0)+(c.items and 1 or 0)+(c.category and 1 or 0)
            check(forms==1,p,"exactly one item/items/category required")
            if c.item then check(item(c.item),p,"invalid item") end
            if c.items then
                check(type(c.items)=="table" and #c.items>0 and #c.items<=100,p,"1..100 items required")
                for _,id in ipairs(c.items) do check(item(id),p,"invalid item") end
            end
            if c.category then check(c.category=="CANNED_FOOD",p,"unsupported item category") end
            if c.excludeItems then
                check(type(c.excludeItems)=="table" and #c.excludeItems<=100,p,"invalid exclusions")
                for _,id in ipairs(c.excludeItems) do check(item(id),p,"invalid exclusion") end
            end
            if c.itemRules then check(type(c.itemRules)=="table" and type(c.itemRules.requireFull)=="boolean",p,"invalid itemRules") end
            if t=="TURN_IN_ITEM" then check(not optional and c.consume==true and c.amount<=100,p,"mandatory consuming delivery, max 100 per objective") end
        end
        if t=="IN_AREA" then check(B.areaValid(c),p,"invalid area rectangle") end
        if c.area then check(B.areaValid(c.area),p,"invalid area") end
        if t=="SKILL_LEVEL" or t=="HAS_TRAIT" or t=="PROFESSION" then check(C.id(c.id),p,"invalid native identifier") end
        if t=="SKILL_LEVEL" then check(c.amount<=10,p,"skill level > 10") end
        if t=="ONLINE" or t=="SAFEHOUSE_OWNER" or t=="SAFEHOUSE_MEMBER" or t=="FACTION_MEMBER" or t=="HAS_TRAIT" or t=="PROFESSION" or t=="IN_AREA" or t=="MAINLINE_START" or t=="CASINO_MEMBER_CARD" or t=="CASINO_AT_TABLE" then check(c.amount==1,p,"boolean goal amount must be 1") end
        if C.eventTypes[t] then
            check(C.id(c.source),p..".source","server adapter source required")
            if c.filters then
                check(type(c.filters)=="table",p,"filters object required")
                local n=0
                for key,value in pairs(c.filters) do
                    n=n+1;check(n<=16 and C.id(key) and (type(value)=="string" or type(value)=="number" or type(value)=="boolean"),p,"invalid filter")
                end
            end
            if c.minimums then
                check(type(c.minimums)=="table",p,"minimums object required")
                local n=0
                for key,value in pairs(c.minimums) do
                    n=n+1;check(n<=16 and C.id(key) and C.integer(value,0,10000000),p,"invalid numeric minimum")
                end
                check(n>0,p,"minimums cannot be empty")
            end
            if t=="NPC_DIALOGUE_CONFIRMED" then
                check(c.filters and ((type(c.filters.npcId)=="string" and #c.filters.npcId>0)
                    or (type(c.filters.npcKey)=="string" and #c.filters.npcKey>0)
                    or (type(c.filters.storyKey)=="string" and #c.filters.storyKey>0))
                    and type(c.filters.dialogueId)=="string" and #c.filters.dialogueId>0,p,"stable npcId or npcKey, and dialogueId required")
            end
            if c.bind then fieldMap(c.bind,p..".bind") end
            if c.requireBindings then fieldMap(c.requireBindings,p..".requireBindings") end
            if c.rewardTaskId or c.rewardSlotId then
                check(C.id(c.rewardTaskId) and C.id(c.rewardSlotId),p,"rewardTaskId + rewardSlotId required")
            end
        else
            check(c.source==nil and c.filters==nil and c.minimums==nil and c.bind==nil and c.requireBindings==nil
                and c.rewardTaskId==nil and c.rewardSlotId==nil,p,"event fields on native objective")
        end
    end
    walk(root,path or "objective",0,false)
    return root
end
function O.matches(c,event,row)
    if c.type~=event.type or c.source~=event.source then return false end
    for key,value in pairs(c.filters or {}) do if event.data[key]~=value then return false end end
    for key,value in pairs(c.minimums or {}) do
        local actual=event.data[key]
        if type(actual)~="number" or actual~=actual or actual==math.huge or actual==-math.huge or actual<value then return false end
    end
    if c.rewardTaskId then
        local issuer=row.tasks[c.rewardTaskId]
        local entry=issuer and issuer.reward.entries and issuer.reward.entries[c.rewardSlotId]
        if not entry or entry.status~="done" or event.data.grantKey~=row.account..":"..c.rewardTaskId..":"..c.rewardSlotId then return false end
    end
    for field,binding in pairs(c.requireBindings or {}) do
        if not row.bindings or row.bindings[binding]==nil or row.bindings[binding]~=event.data[field] then return false end
    end
    for field,binding in pairs(c.bind or {}) do
        local value=event.data[field]
        if (type(value)~="string" and type(value)~="number") or (row.bindings and row.bindings[binding]~=nil and row.bindings[binding]~=value) then return false end
    end
    return true
end
O.native=Native.native
O.itemsMatch=Native.itemsMatch
return O
