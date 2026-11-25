-- Stable pose IDs. Only native clips are required; optional providers keep their own assets.
-- Source: user-supplied IZHumanMannequin mannequin scripts and Fuu B42 AnimSets.
local P={default="pose01",rows={
    {id="pose01",source="base",clip="pose01"},
    {id="pose02",source="base",clip="pose02"},
    {id="pose03",source="base",clip="pose03"},
    {id="idle",source="idle",clip="Idle"},
    {id="sit_ground",source="native",clip="Bob_SitGround_Out"},
    {id="sit_fire",source="native",clip="Bob_SitGround_WarmHands"},
    {id="sleep_ground",source="native",clip="Bob_SitGround_SleepIdle"},
    {id="surrender",source="native",clip="Bob_EmoteSurrender"},
    {id="dead_front",source="native",clip="Zombie_Idle_FloorOnFront"},
    {id="dead_back",source="dead",clip="deadbody_default"},
    {id="arms_crossed",source="fuu",clip="BobRPA_ArmsCrossed"},
    {id="at_ease",source="fuu",clip="BobRPA_AtEase"},
    {id="hand_hip",source="fuu",clip="BobRPA_HandOnHip"},
    {id="hands_waist",source="fuu",clip="BobRPA_HandsAtWaist"},
    {id="hands_behind",source="fuu",clip="BobRPA_HandsBehindBack"},
    {id="hands_pockets",source="fuu",clip="BobRPA_HandsInPockets"},
    {id="hands_belt",source="fuu",clip="BobRPA_CIA"},
    {id="hands_hips",source="fuu",clip="BobRPA_HandsOnHips"},
    {id="hold_arm",source="fuu",clip="BobRPA_HoldArmFront"},
    {id="kneel",source="fuu",clip="BobRPA_Kneel"},
    {id="lean_back",source="fuu",clip="BobRPA_LeanBack"},
    {id="lean_forward",source="fuu",clip="BobRPA_LeanForward"},
    {id="lean_left",source="fuu",clip="BobRPA_LeanSide"},
    {id="lean_right",source="fuu",clip="BobRPA_LeanSide_r"},
    {id="lie_back",source="fuu",clip="BobRPA_LieOnBack"},
    {id="lie_floor",source="fuu",clip="BobRPA_LieOnFloor"},
    {id="lie_side",source="fuu",clip="BobRPA_LieOnSide"},
    {id="chair1",source="fuu",clip="BobRPA_SitChair1"},
    {id="chair_prim",source="fuu",clip="BobRPA_SitChairPrim"},
    {id="chair_prim2",source="fuu",clip="BobRPA_SitChairPrim2"},
    {id="chair_proper",source="fuu",clip="BobRPA_SitChairProper"},
    {id="chair_proper2",source="fuu",clip="BobRPA_SitChairProper2"},
    {id="chair_side",source="fuu",clip="BobRPA_SitChairSide"},
    {id="sit_crossed",source="fuu",clip="BobRPA_SitCrossedLegs"},
    {id="sit_knees_up",source="fuu",clip="BobRPA_SitKneesUp"},
    {id="sit_lounging",source="fuu",clip="BobRPA_SitLounging"},
    {id="sit_on_knees",source="fuu",clip="BobRPA_SitOnKnees"},
    {id="sit_sideways",source="fuu",clip="BobRPA_SitSideways"},
    {id="squat",source="fuu",clip="BobRPA_Squat"},
    {id="injured",source="fuu",clip="BobRPA_Injured"},
    {id="family_guy",source="fuu",clip="BobRPA_FamilyGuy"},
    {id="do_it_to_em",source="fuu",clip="BobRPA_DoItToEm"},
    {id="jack_o",source="fuu",clip="BobRPA_JackO"},
    {id="dad_twerk",source="fuu",clip="BobRPA_DadTwerk"},
    {id="fetal",source="iz",clip="Fetal"},
    {id="hold_pistol",source="iz",clip="HoldPistol"},
    {id="hold_rifle",source="iz",clip="HoldRifle"},
    {id="lay_back",source="iz",clip="LayingBack"},
    {id="lay_back2",source="iz",clip="LayingBack2"},
    {id="lay_side",source="iz",clip="LayingSide"},
    {id="lay_stomach",source="iz",clip="LayingStomach"},
    {id="lay_stomach2",source="iz",clip="LayingStomach2"},
    {id="lean_low",source="iz",clip="LeanLow"},
    {id="dead_wall",source="iz",clip="deadAgainstWall"},
}}
local index={}
for _,row in ipairs(P.rows) do index[row.id]=row end
local cache
local function modEnabled(id)
    if not getActivatedMods then return false end
    local mods=getActivatedMods()
    return mods and (mods:contains(id) or mods:contains("\\"..id)) or false
end
local function scripts()
    if cache then return cache end
    cache={names={}}
    local list=getScriptManager():getAllMannequinScripts()
    for i=0,list:size()-1 do cache.names[list:get(i):getName()]=true end
    cache.fuu=modEnabled("FuusRoleplayPosesB42") or cache.names["DL_Male01_armsCrossedRPA"]==true
    return cache
end
function P.Reset()cache=nil end
function P.ScriptName(row,skin)
    if row.source=="iz" then return "DL_"..skin.."_"..row.clip end
    return "WinterHome_"..skin..(row.id==P.default and "" or "_"..row.id)
end
function P.Available(id)
    local row=index[id]
    if not row then return false end
    if row.source~="iz" and row.source~="fuu" then return true end
    local s=scripts()
    if row.source=="fuu" and not s.fuu then return false end
    for _,sex in ipairs({"Male","Female"}) do
        for i=1,5 do
            if not s.names[P.ScriptName(row,sex..string.format("%02d",i))] then return false end
        end
    end
    return true
end
function P.Effective(id)
    return P.Available(id) and id or P.default
end
function P.Resolve(id,skin)
    return P.ScriptName(index[P.Effective(id)],skin)
end
function P.Catalog()
    local out={}
    for _,row in ipairs(P.rows) do
        if P.Available(row.id) then out[#out+1]={id=row.id,source=row.source} end
    end
    return out
end
function P.ValidEdit(id,old)
    return type(id)=="string" and (P.Available(id) or (id==old and index[id]~=nil))
end
return P
