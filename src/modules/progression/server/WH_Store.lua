-- Double-buffered, verified snapshots. A corrupt slot fails closed; never replay
-- an older unpaid snapshot after an external reward may have succeeded.
local F=require 'MewrenActivity/Tasks/MAT_Config'
local J=require 'MewrenActivity/Tasks/MAT_JSON'
local S={}
local cache={}
function S.characterKey(username)
 assert(type(username)=='string' and username~='','invalid_character')
 return (username:gsub('.',function(c)return string.format('%02x',string.byte(c))end))
end
function S.load(key,initial)
 if cache[key] then assert(not cache[key].broken,'ledger locked');return cache[key] end
 assert(key:match('^[%w_]+$'),'invalid ledger key')
 local row
 for slot=0,1 do
  local raw=F.read('WinterHome/'..key..'_'..slot..'.json',false,true)
  if raw then
   local candidate=J.decode(raw)
   assert(type(candidate)=='table' and type(candidate.seq)=='number' and candidate.seq%2==slot,'corrupt WinterHome ledger '..key)
   if not row or candidate.seq>row.seq then row=candidate end
  end
 end
 row=row or initial;row.seq=row.seq or 0;cache[key]=row
 return row
end
function S.save(key,row)
 assert(not row.broken,'ledger locked')
 row.seq=(row.seq or 0)+1
 local ok,err=pcall(F.write,'WinterHome/'..key..'_'..(row.seq%2)..'.json',J.encode(row))
 if not ok then row.broken=true;error(err) end
end
return S
