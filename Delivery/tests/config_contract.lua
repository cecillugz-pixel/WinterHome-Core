local root=assert(arg[1]);local base=root..'/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/media/lua/'
package.path=base..'shared/?.lua;'..base..'server/?.lua;'..package.path
local configBase=root..'/01_Workshop_Upload_Mewren_ActivityCenter/ServerConfig/'
function getFileReader(path)
 local f=io.open(configBase..path);if not f then return nil end
 return {readLine=function()return f:read('*l')end,close=function()f:close()end}
end
function listFilesInZomboidLuaDirectory(path)
 local p=assert(io.popen("find '"..configBase..path.."' -maxdepth 1 -name '*.json'"));local rows={}
 for name in p:lines()do rows[#rows+1]=name end;p:close()
 return {size=function()return #rows end,get=function(_,i)return rows[i+1]end}
end
local F=require 'MewrenActivity/Tasks/MAT_Config'
local pool=assert(F.load());assert(pool.enabled and pool.rules.taskCount==7 and pool.rules.maxRewardClaims==3)
local Draw=require 'MewrenActivity/Tasks/MAT_Draw';local C=require 'MewrenActivity/Tasks/MAT_Core'
math.randomseed(911)
local ratios={}
for i=1,1000 do
 local rows=Draw.draw(pool,math.random,C.copy);assert(#rows==7)
 local counts={COMBAT=0,DELIVERY=0,CRAFT=0};local seen={}
 for _,t in ipairs(rows) do
  local d=t.definition;counts[d.category]=counts[d.category]+1
  local key=d.exclusiveGroup or d.id;assert(not seen[key]);seen[key]=true
  assert(d.rewards.guildReputation==(d.category=='COMBAT' and 20 or 0))
 end
 assert(counts.COMBAT>0 and counts.DELIVERY>0 and counts.CRAFT>0)
 ratios[table.concat({counts.COMBAT,counts.DELIVERY,counts.CRAFT},'/')]=true
end
local n=0;for _ in pairs(ratios)do n=n+1 end
assert(n>2,'arbitrary ratios must not collapse to the two retired patterns')
print('PASS actual supplied pool: '..#pool.tasks..' enabled definitions, 1000 draws, '..n..' valid proportions, original exclusive groups respected, configured reputation validated')
