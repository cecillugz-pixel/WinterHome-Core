-- Category coverage is mandatory; task variants never increase category odds.
MAT_Draw=MAT_Draw or {}
local D=MAT_Draw
local categories={"COMBAT","DELIVERY","CRAFT"}
local function index(tasks)
    local groups,byKey={},{}
    for _,task in ipairs(tasks) do
        local key=task.exclusiveGroup or task.id
        local group=byKey[key]
        if not group then group={variants={}};byKey[key]=group;groups[#groups+1]=group end
        local variants=group.variants[task.category]
        if not variants then variants={};group.variants[task.category]=variants end
        variants[#variants+1]=task
    end
    return groups
end
-- At most three categories: a small matching prevents a cross-category
-- exclusive group from consuming another category's only available choice.
local function covers(groups,used,required)
    local assigned={}
    local function match(category,seen)
        for i,group in ipairs(groups) do
            if not used[i] and not seen[i] and group.variants[category] then
                seen[i]=true
                if not assigned[i] or match(assigned[i],seen) then assigned[i]=category;return true end
            end
        end
        return false
    end
    for _,category in ipairs(required) do if not match(category,{}) then return false end end
    return true
end
function D.valid(tasks,count)
    local groups=index(tasks)
    local covered=covers(groups,{},categories)
    if #groups>=count and covered then return true end
    -- Diagnostics are built only for rejected configuration candidates.
    -- Count enabled tasks separately from distinct selectable groups.
    local counts={COMBAT=0,DELIVERY=0,CRAFT=0}
    for _,task in ipairs(tasks) do counts[task.category]=(counts[task.category] or 0)+1 end
    local missing={}
    for _,category in ipairs(categories) do
        if counts[category]==0 then missing[#missing+1]=category end
    end
    local reasons={}
    if #groups<count then reasons[#reasons+1]="insufficient distinct exclusiveGroup/id values" end
    if #missing>0 then reasons[#reasons+1]="missing categories: "..table.concat(missing,",")
    elseif not covered then reasons[#reasons+1]="exclusiveGroup conflict prevents three-category coverage" end
    return false,string.format("enabled=%d; distinctGroups=%d/%d; COMBAT=%d; DELIVERY=%d; CRAFT=%d; %s",
        #tasks,#groups,count,counts.COMBAT,counts.DELIVERY,counts.CRAFT,table.concat(reasons,"; "))
end
function D.draw(pool,random,copy)
    random=random or function(n) return ZombRand(n)+1 end
    local groups=index(pool.tasks)
    if #groups<pool.rules.taskCount or not covers(groups,{},categories) then error("all three categories and five distinct groups required") end
    local used,selected={},{}
    local order={categories[1],categories[2],categories[3]}
    for i=#order,2,-1 do local j=random(i);order[i],order[j]=order[j],order[i] end
    local function candidates(category,remaining)
        local available={}
        for i,group in ipairs(groups) do
            if not used[i] and group.variants[category] then
                used[i]=true
                if not remaining or covers(groups,used,remaining) then available[#available+1]=i end
                used[i]=nil
            end
        end
        return available
    end
    local function pick(category,available)
        local i=available[random(#available)]
        local variants=groups[i].variants[category]
        local total=0;for _,task in ipairs(variants) do total=total+task.weight end
        local ticket=random(total);local chosen
        for _,task in ipairs(variants) do ticket=ticket-task.weight;if ticket<=0 then chosen=task;break end end
        used[i]=true
        selected[#selected+1]={definition=copy(chosen),progress=0,claimed=false}
    end
    for i,category in ipairs(order) do
        local remaining={};for j=i+1,#order do remaining[#remaining+1]=order[j] end
        pick(category,candidates(category,remaining))
    end
    for i=#selected+1,pool.rules.taskCount do
        local available,choices={},{}
        for _,category in ipairs(categories) do
            local list=candidates(category)
            if #list>0 then choices[#choices+1]=category;available[category]=list end
        end
        local category=choices[random(#choices)]
        pick(category,available[category])
    end
    for i=#selected,2,-1 do local j=random(i);selected[i],selected[j]=selected[j],selected[i] end
    return selected
end
return D
