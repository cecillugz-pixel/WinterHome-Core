local root=assert(arg[1]);local base=root..'/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/media/lua/'
-- Model the actual PZ shared pass: server directories are not searchable yet.
package.path=base..'shared/?.lua'
function isClient()return false end
local callbacks={}
Events={OnGameStart={Add=function(fn)callbacks.game=fn end},OnServerStarted={Add=function(fn)callbacks.server=fn end}}
local bridge=require 'MewrenGuild_Backend'
assert(type(bridge)=='table' and callbacks.game and callbacks.server)
assert(MewrenGuildServer==nil and WinterHomeProgress==nil and WinterHomeRewards==nil)
assert(not package.loaded['WinterHome/WH_Progress'] and not package.loaded['WinterHome/WH_Store'])
local file=io.open(base..'shared/MewrenGuild/MewrenGuild_Backend.lua');assert(file==nil,'server implementation must not remain in shared')
assert(io.open(base..'server/MewrenGuild/MewrenGuild_Backend.lua'))
print('PASS PZ shared-first loading with server search path absent: no server ledger require, no partial guild registry, implementation exists only in server')
