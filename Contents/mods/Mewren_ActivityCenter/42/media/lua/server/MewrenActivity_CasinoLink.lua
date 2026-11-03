-- Package composition only; original modules keep their rules, data and channels.
if isClient() then return end
require "MewrenActivity/Mainline/MML_Server"
require "MewrenCasino_Runtime"
local quest=MewrenCasino and MewrenCasino.Quest
assert(quest and quest.install(),"integrated casino/mainline bridge unavailable")
