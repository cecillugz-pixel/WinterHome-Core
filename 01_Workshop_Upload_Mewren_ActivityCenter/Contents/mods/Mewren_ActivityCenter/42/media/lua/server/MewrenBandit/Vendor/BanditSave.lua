-- Bandits B42.21 adapter; see THIRD_PARTY_BANDITS.md.
-- Fixed services are recovered by Server.Recover on the authoritative tick.
-- OnZombieUpdate is not the only recovery trigger: co-op clients may own updates.
-- Persist a position even when the carrier's outfit ID changes before saving.
local function onSave()
    if isClient() then return end
    local S=MewrenNPC and MewrenNPC.Server
    if not S then return end
    S.Init()
    for _,d in pairs(S.db.entries) do
        local body,brain=S.Body(d.id)
        if body and brain then
            brain.restorePoint={x=body:getX(),y=body:getY(),z=body:getZ()}
        end
    end
end
Events.OnSave.Add(onSave)
