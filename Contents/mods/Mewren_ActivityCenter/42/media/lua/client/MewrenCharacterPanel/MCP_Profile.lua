-- Live game data only. No demonstration skills or traits are added.
local MCP=require "MewrenCharacterPanel/MCP_Core"
local P={}
MCP.Profile=P
local safe=MCP.safe
function P.skills(player)
    local groups,byParent,total={},{},0
    local list=PerkFactory and PerkFactory.PerkList
    if not player or not list then return groups,total end
    for i=0,list:size()-1 do
        local perk=list:get(i)
        local parent=perk and perk:getParent()
        if parent and parent~=Perks.None then
            local id=tostring(parent:getId())
            local group=byParent[id]
            if not group then
                group={id=id,name=tostring(parent:getName()),rows={}}
                byParent[id]=group;groups[#groups+1]=group
            end
            local level=math.max(0,math.min(10,tonumber(player:getPerkLevel(perk)) or 0))
            local xp=tonumber(player:getXp():getXP(perk)) or 0
            local base=tonumber(perk:getTotalXpForLevel(level)) or 0
            local goal=level<10 and tonumber(perk:getTotalXpForLevel(level+1)) or base
            group.rows[#group.rows+1]={id=tostring(perk:getId()),name=tostring(perk:getName()),
                perk=perk,level=level,xp=xp,base=base,goal=goal,boost=tonumber(safe(function()return player:getXp():getPerkBoost(perk)end)) or 0,
                progress=level>=10 and 1 or math.max(0,math.min(1,(xp-base)/math.max(1,goal-base)))}
            total=total+level
        end
    end
    return groups,total
end
function P.traits(player)
    local rows={}
    if not player then return rows end
    local holder=player:getCharacterTraits()
    local known=holder and holder:getKnownTraits()
    if not known then return rows end
    for i=0,known:size()-1 do
        local trait=known:get(i)
        if trait and player:hasTrait(trait) then
            local id=tostring(trait)
            local def=CharacterTraitDefinition and safe(function() return CharacterTraitDefinition.getCharacterTraitDefinition(trait) end)
            rows[#rows+1]={id=id,name=def and tostring(def:getUIName()) or id,
                description=def and tostring(def:getDescription() or "") or "",
                texture=def and safe(function() return def:getTexture() end)}
        end
    end
    table.sort(rows,function(a,b) return a.name<b.name end)
    return rows
end
function P.profession(player)
    local unknown=MCP.text("UnknownProfession",getText("IGUI_WinterHome0844_c9ddb0d5465d"))
    if not player then return unknown end
    local descriptor=player:getDescriptor()
    local id=descriptor and descriptor:getCharacterProfession()
    local def=id and CharacterProfessionDefinition and safe(function() return CharacterProfessionDefinition.getCharacterProfessionDefinition(id) end)
    if def then return tostring(def:getUIName()),safe(function() return def:getTexture() end) end
    return id and tostring(id) or unknown,nil
end
return P
