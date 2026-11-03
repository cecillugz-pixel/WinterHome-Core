-- Configuration and matching only; no concrete event recipe lists.
MACE_Behavior = MACE_Behavior or {}
local B = MACE_Behavior
local C = require "MewrenActivity/Events/MACE_Core"
B.types = {CRAFT_RECIPE=true, MAGAZINE_LOAD=true, VEHICLE_REPAIR=true, PRIZE_WHEEL_SPIN=true}

function B.areaValid(a)
    if type(a) ~= "table" then return false end
    for _, k in ipairs({"x1","y1","x2","y2"}) do
        if not C.integer(a[k],-100000,100000) then return false end
    end
    return a.x1<=a.x2 and a.y1<=a.y2 and (a.z==nil or C.integer(a.z,-20,50))
end
function B.inside(a,player)
    if not a then return true end
    local x,y,z=player:getX(),player:getY(),player:getZ()
    return x>=a.x1 and x<=a.x2 and y>=a.y1 and y<=a.y2 and (a.z==nil or z==a.z)
end
local function qualified(id)
    return type(id)=="string" and #id<=240 and id:match("^[%w_]+%..+$")~=nil
        and not id:find("[%c]")
end
local function list(value,path,check,validator)
    check(type(value)=="table" and #value>=1 and #value<=100,path,"1..100 identifiers required")
    local seen={}
    for i,id in ipairs(value) do
        check(validator(id) and not seen[id],path.."["..i.."]","invalid or duplicate identifier")
        seen[id]=true
    end
    return seen
end
function B.validate(c,path,check)
    if not B.types[c.type] then return false end
    check(c.area==nil or B.areaValid(c.area),path..".area","invalid rectangle")
    if c.type=="CRAFT_RECIPE" then
        c._nbaRecipes=list(c.recipes,path..".recipes",check,qualified)
    elseif c.type=="MAGAZINE_LOAD" and c.magazines~=nil then
        c._nbaMagazines=list(c.magazines,path..".magazines",check,qualified)
    elseif c.type=="VEHICLE_REPAIR" and c.parts~=nil then
        c._nbaParts=list(c.parts,path..".parts",check,function(v)
            return type(v)=="string" and #v>0 and #v<=120 and not v:find("[%c]")
        end)
    end
    return true
end
local function allowed(set,list,id)
    if set then return set[id]==true end
    if not list then return true end
    for _,candidate in ipairs(list) do if candidate==id then return true end end
    return false
end
-- Both task objectives and activity/campaign conditions use this matching
-- algorithm. Only the presence of a spatial restriction is caller-specific.
function B.matchesAction(c,kind,identifier,player,checkArea)
    if c.type~=kind or (checkArea and not B.inside(c.area,player)) then return false end
    if kind=="CRAFT_RECIPE" then
        return allowed(c._nbaRecipes,c.recipes,identifier) and (c._nbaRecipes~=nil or c.recipes~=nil)
    end
    if kind=="PRIZE_WHEEL_SPIN" then return true end
    if kind=="MAGAZINE_LOAD" then return allowed(c._nbaMagazines,c.magazines,identifier) end
    if kind=="VEHICLE_REPAIR" then return allowed(c._nbaParts,c.parts,identifier) end
    return false
end
function B.matches(c,kind,identifier,player)
    return B.matchesAction(c,kind,identifier,player,true)
end
function B.indexInterest(index,c)
    local set=index[c.type] or {}
    index[c.type]=set
    local ids=c._nbaRecipes or c._nbaMagazines or c._nbaParts
    if ids then for id in pairs(ids) do set[id]=true end else set["*"]=true end
end
function B.interested(index,kind,identifier)
    local set=index[kind]
    return set and (identifier==nil or set["*"] or set[identifier]) or false
end
local function method(obj,name)
    local ok,value=pcall(function() return obj[name] and obj[name](obj) end)
    return ok and value or nil
end
function B.recipeId(recipe)
    if not recipe then return nil end
    -- CraftRecipe.name is internal; Recipe.getName is translated, so prefer originalname.
    local module=method(recipe,"getModule")
    local moduleName=module and method(module,"getName")
    local name=method(recipe,"getOriginalname") or method(recipe,"getName")
    if type(moduleName)=="string" and type(name)=="string" then
        if name:sub(1,#moduleName+1)==moduleName.."." then return name end
        return moduleName.."."..name
    end
    local full=method(recipe,"getFullType") or method(recipe,"getScriptObjectFullType")
    return qualified(full) and full or nil
end
return B
