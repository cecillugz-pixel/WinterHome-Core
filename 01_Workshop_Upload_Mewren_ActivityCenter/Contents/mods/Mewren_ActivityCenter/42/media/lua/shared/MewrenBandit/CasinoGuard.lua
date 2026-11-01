require "MewrenBandit/NativeShared"
local FixedPost=require "MewrenBandit/FixedPost"
MCZombiePrograms=MCZombiePrograms or {}
MCZombiePrograms.CasinoGuard={}
function MCZombiePrograms.CasinoGuard.Prepare(body)
    FixedPost.Apply(body,MCBanditBrain.Get(body))
    return {status=true,next="Main",tasks={}}
end
function MCZombiePrograms.CasinoGuard.Main(body)
    FixedPost.Apply(body,MCBanditBrain.Get(body))
    return {status=true,next="Main",tasks={}}
end
