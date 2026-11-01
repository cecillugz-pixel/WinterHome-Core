-- Per-player teaching and service visibility for the two bundled casino stories.
-- Services remain registered normally; no NPC-global action switches are changed.
if isClient() then return end
local N=require "MewrenBandit/API"
local Identity=require "MewrenActivity/Tasks/MAT_Core"
local A={}
local stages={membership=2,chips=3,gifts=4,tickets=8}
local function bundled(d)
    return d and (d.storyKey=="wh4_mia" or d.storyKey=="wh4_gustav")
end
function A.flags(player,d,create)
    local id,err=Identity.identity(player)
    if not id then return nil,err end
    local db=N.Server.db
    if create then db.storyFlags=db.storyFlags or {};db.storyFlags[id]=db.storyFlags[id] or {} end
    local account=db.storyFlags and db.storyFlags[id]
    local scope=bundled(d) and "casinoStory" or d.id
    if create then account[scope]=account[scope] or {} end
    return account and account[scope]
end
local function state(player,number)
    return require("MewrenActivity/Mainline/MML_Server").queryNPC(player,string.format("wh4_casino_%02d",number))
end
local function applies(d,action)
    return d and d.dialogueMode=="story" and d.storyKey=="wh4_mia" and stages[action]~=nil
end
function A.allowed(player,d,action)
    if not applies(d,action) then return true end
    -- Old completed saves get their normal business entries immediately.
    for i=stages[action],9 do
        local t=state(player,i)
        if t and t.state~="inactive" then return true end
    end
    return false
end
function A.visible(player,d,action)
    if not applies(d,action) then return true end
    if not A.allowed(player,d,action) then return false end
    local flags=A.flags(player,d)
    if flags and flags["tutorial_"..action.."_done"] then return true end
    for i=stages[action],9 do
        local t=state(player,i)
        if t and (t.state=="completed" or t.state=="claimed" or (i>stages[action] and t.state=="active")) then return true end
    end
    return false
end
function A.opened(player,d,action)
    if not applies(d,action) then return end
    local flags=A.flags(player,d,true)
    if flags then flags["tutorial_"..action.."_done"]=true end
end
return A
