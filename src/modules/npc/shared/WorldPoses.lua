-- Single-Core pose catalog. Every non-vanilla clip is bundled in assets/npc/42/anims_X.
local P={default="pose01",rows={
    {id="pose01",source="base",clip="pose01"},
    {id="pose02",source="base",clip="pose02"},
    {id="pose03",source="base",clip="pose03"},
    {id="idle",source="native",clip="Idle"},
    {id="sit_ground",source="native",clip="Bob_SitGround_Out"},
    {id="sit_fire",source="native",clip="Bob_SitGround_WarmHands"},
    {id="sleep_ground",source="native",clip="Bob_SitGround_SleepIdle"},
    {id="surrender",source="native",clip="Bob_EmoteSurrender"},
    {id="dead_front",source="native",clip="Zombie_Idle_FloorOnFront"},
    {id="dead_back",source="native",clip="deadbody_default"},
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
    {id="fetal",source="iz",clip="TTRP_FetalPosition"},
    {id="hold_pistol",source="iz",clip="TTRP_HoldPistol"},
    {id="hold_rifle",source="iz",clip="TTRP_HoldRifle"},
    {id="lay_back",source="iz",clip="TTRP_Snowangel"},
    {id="lay_back2",source="iz",clip="Zombie_DeadToCrawl"},
    {id="lay_side",source="iz",clip="TTRP_Lying-Asleep"},
    {id="lay_stomach",source="iz",clip="TTRP_LyingInjured2"},
    {id="lay_stomach2",source="iz",clip="TTRP_Lying-Sleeping2"},
    {id="lean_low",source="iz",clip="TTRP_ClutchingToilet"},
    {id="dead_wall",source="iz",clip="Zombie_DeadAgainstWall"},
}}
local index={}
for _,row in ipairs(P.rows) do index[row.id]=row end
function P.Available(id) return type(id)=="string" and index[id]~=nil end
function P.Effective(id) return P.Available(id) and id or P.default end
function P.ScriptName(row,skin)
    return "WinterHome_"..skin..(row.id==P.default and "" or "_"..row.id)
end
function P.Resolve(id,skin) return P.ScriptName(index[P.Effective(id)],skin) end
function P.Catalog()
    local out={}
    for _,row in ipairs(P.rows) do out[#out+1]={id=row.id,source=row.source} end
    return out
end
function P.ValidEdit(id,old) return P.Available(id) end
return P
