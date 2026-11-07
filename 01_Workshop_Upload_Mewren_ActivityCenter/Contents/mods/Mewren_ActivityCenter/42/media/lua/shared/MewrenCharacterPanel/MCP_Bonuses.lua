-- Presentation contract for WinterHome-owned effects only. No native XP/trait
-- multipliers are inspected here; gameplay remains owned by each source system.
if MewrenCharacterBonusRegistry then return MewrenCharacterBonusRegistry end
local B={MODULE='MewrenCharacterPanel',stats={},providers={}}
MewrenCharacterBonusRegistry=B
local function finite(n)return type(n)=='number' and n==n and n~=math.huge and n~=-math.huge end
local function clean(v,max)
 if type(v)~='string' or #v>(max or 192) or v:find('[%c<>]') then return nil end
 return v~='' and v or nil
end
function B.registerStat(id,spec)
 assert(clean(id,96) and type(spec)=='table','invalid bonus stat')
 B.stats[id]=spec
end
function B.registerProvider(id,reader)
 assert(clean(id,96) and type(reader)=='function','invalid bonus provider')
 B.providers[id]=reader -- stable keys replace registrations; no duplicate sources
end
B.registerStat('xp',{labelKey='UI_MCP_BonusXP',unit='percent',scope='active_skills'})
B.registerStat('damage',{labelKey='UI_MCP_BonusDamage',unit='percent',scope='weapon_hits'})
B.registerStat('endurance',{labelKey='UI_MCP_BonusEndurance',unit='percent',scope='recovery'})
function B.normalize(row,provider)
 if type(row)~='table' or not clean(row.stat,96) or not finite(row.value) or row.value==0 then return nil end
 if row.expiresAt~=nil and not finite(row.expiresAt) then return nil end
 local spec=B.stats[row.stat] or {}
 local unit=spec.unit or row.unit or 'percent'
 if unit~='percent' and unit~='points' and unit~='flat' then return nil end
 local stack=spec.stack or row.stack or 'sum'
 if stack~='sum' and stack~='multiply' then return nil end
 return {stat=row.stat,value=row.value,unit=unit,stack=stack,
  scope=clean(spec.scope or row.scope,96) or '',labelKey=clean(spec.labelKey or row.labelKey),
  label=clean(spec.label or row.label) or row.stat,scopeKey=clean(spec.scopeKey or row.scopeKey),
  source=provider,sourceName=clean(row.sourceName) or provider,
  sourceKey=clean(row.sourceKey),expiresAt=row.expiresAt}
end
function B.aggregate(contributions,now)
 local rows,groups={},{}
 for _,row in ipairs(contributions or {}) do
  if not row.expiresAt or row.expiresAt>now then
   local key=row.stat..'|'..row.unit..'|'..row.scope..'|'..row.stack
   local g=groups[key]
   if not g then
    g={stat=row.stat,labelKey=row.labelKey,label=row.label,unit=row.unit,scope=row.scope,
     scopeKey=row.scopeKey,stack=row.stack,value=0,sources={}}
    groups[key]=g;rows[#rows+1]=g
   end
   if row.stack=='multiply' then g.value=(1+g.value)*(1+row.value)-1 else g.value=g.value+row.value end
   g.sources[#g.sources+1]=row
  end
 end
 local visible={}
 for _,row in ipairs(rows) do if finite(row.value) and math.abs(row.value)>0.000000001 then visible[#visible+1]=row end end
 table.sort(visible,function(a,b)
  local priority={xp=1,damage=2,endurance=3}
  local ap,bp=priority[a.stat] or 100,priority[b.stat] or 100
  if ap~=bp then return ap<bp end
  if a.stat~=b.stat then return a.stat<b.stat end
  return a.scope<b.scope
 end)
 return visible
end
function B.collect(player,now)
 local snapshot={schemaVersion=1,capturedAt=now,contributions={},unavailable={}}
 local ids={};for id in pairs(B.providers)do ids[#ids+1]=id end;table.sort(ids)
 for _,id in ipairs(ids)do
  local ok,rows=pcall(B.providers[id],player,now)
  if ok and type(rows)=='table' then
   for _,row in ipairs(rows)do
    local normalized=B.normalize(row,id)
    if normalized and (not normalized.expiresAt or normalized.expiresAt>now)then
     snapshot.contributions[#snapshot.contributions+1]=normalized
    end
   end
  elseif not ok then snapshot.unavailable[#snapshot.unavailable+1]=id end
 end
 return snapshot
end
function B.format(row)
 local value=row.value*(row.unit=='percent' and 100 or 1)
 local number=string.format('%.2f',math.abs(value)):gsub('0+$',''):gsub('%.$','')
 return (value>=0 and '+' or '-')..number..(row.unit=='percent' and '%' or '')
end
return B
