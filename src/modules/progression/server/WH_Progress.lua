if isClient and isClient() then return end
local Store=require 'WinterHome/WH_Store'
local C=require 'MewrenActivity/Tasks/MAT_Core'
local W={}
WinterHomeProgress=W
local sessions=setmetatable({},{__mode='k'})
local samplingOnline,onlineDirty,weeksDirty=false,false,false
local ONLINE_MAX_GAP_SECONDS=15
local weeklyCache=nil
local function invalidateWeeklyCache() weeklyCache=nil end
local function now()return getTimestamp()end
function W.week(at)return math.floor((math.floor(((at or now())+28800)/86400)-4)/7)end
function W.ends(week)return ((week+1)*7+4)*86400-28800 end
-- Character names are the persistent game-world identities. Keep SteamID only
-- for account-level honors and per-board reward eligibility.
local function roleId(name)
 if type(name)~='string' or name=='' then return nil end
 return 'role_'..Store.characterKey(name)
end
function W.roleId(player)
 return player and roleId(player:getUsername()) or nil
end
local function db()
 local d=Store.load('weeks',{week=W.week(),players={},guilds={},playerSchema=2})
 if d.playerSchema==2 then return d end
 -- Preserve the exact pre-upgrade account-keyed snapshot before any writes.
 -- This one-time archive is never rewritten, even on a crash/retry.
 local archiveKey='weekly_legacy_'..tostring(d.week)
 local archive=Store.load(archiveKey,{})
 if archive.broken then error('weekly legacy archive unavailable') end
 if not archive.original then
  archive.original=C.copy(d);archive.createdAt=now()
 end
 -- A failed write can leave an unsaved archive in the in-memory cache. Never
 -- migrate the active week unless the original snapshot was actually saved.
 if (archive.seq or 0)==0 then Store.save(archiveKey,archive) end
 local characters,assignments,unassigned={},{},{}
 for id,record in pairs(d.players or {}) do
  local name=type(record)=='table' and record.username
  local character=roleId(name)
  if type(id)=='string' and id:sub(1,5)=='role_' then character=id end
  if character and not characters[character] then
   local row=C.copy(record)
   -- Preserve provenance for future manual splitting. A display name is the
   -- best available attribution, not proof that all historical kills belong to it.
   if character~=id then row.accountId=id end
   characters[character]=row
   assignments[#assignments+1]={sourceId=id,roleKey=character,username=name,kills=row.kills or 0,seconds=row.seconds or 0}
  else
   -- Never invent a character when the old record lacks a reliable display name.
   unassigned[#unassigned+1]={sourceId=id,record=C.copy(record)}
  end
 end
 d.players=characters;d.playerSchema=2
 d.playerMigration={archive=archiveKey,week=d.week,at=now(),assigned=assignments,unassigned=unassigned}
 Store.save('weeks',d)
 return d
end
local function identities()return Store.load('identities',{users={}})end
function W.bind(player)
 local id=C.identity(player);if not id then return nil end
 local users=identities();local name=player:getUsername()
 if users.users[name]~=id then users.users[name]=id;Store.save('identities',users) end
 if W.resolveOffline then W.resolveOffline(name,id) end
 if WinterHomeChatTitlesServer then WinterHomeChatTitlesServer.join(player,id) end
 return id
end
function W.accountForName(name)return identities().users[name]end
local function honors(id)
 local h=Store.load('honor_'..id,{badges={personalTop3=0,personalTop10=0,guildTop3=0},applied={},titles={},equipped={}})
 h.titles=h.titles or {};h.equipped=h.equipped or {}
 if h.equipmentVersion~=2 then
  -- Older test builds allowed two slots. Keep personal first, then guild;
  -- preserve ownership of every title and all permanent badge counts.
  local key=h.equipped.title or h.equipped.personal or h.equipped.guild
  h.equipped=key and {title=key} or {};h.equipmentVersion=2
  Store.save('honor_'..id,h)
 end
 return h
end
-- Stable secondary ordering only affects display, never the shared rank.
function W.rank(records,field)
 local rows={}
 for id,record in pairs(records) do
  local value=record[field] or 0
  if value>0 then
   local row=C.copy(record);row.id=id;row.value=value;rows[#rows+1]=row
  end
 end
 table.sort(rows,function(a,b)if a.value~=b.value then return a.value>b.value end return a.id<b.id end)
 local rank,previous=0,nil
 for i,row in ipairs(rows) do if row.value~=previous then rank=i;previous=row.value end row.rank=rank end
 return rows
end
local function award(id,board,week,rank,recipientRole)
 local h=honors(id);local key=tostring(week)..':'..board
 if h.applied[board] and h.applied[board]>=week then return end
 if board=='guild' then h.badges.guildTop3=h.badges.guildTop3+1
 elseif rank<=3 then h.badges.personalTop3=h.badges.personalTop3+1
 elseif rank<=10 then h.badges.personalTop10=h.badges.personalTop10+1 end
 if rank<=10 then
  -- Reward entitlements for personal places 4-10 carry no title.
  h.titles[key]={board=board,rank=rank,hasTitle=rank<=3,expires=W.ends(week+1),claimed=false,recipientRole=recipientRole}
 end
 h.applied[board]=week
 -- Only current award entitlements are kept, never detailed historical boards.
 for k,t in pairs(h.titles) do if t.expires<=now() then h.titles[k]=nil end end
 Store.save('honor_'..id,h)
end
local function offlineKey(name)
 return 'offline_'..(name:gsub('.',function(c)return string.format('%02x',string.byte(c))end))
end
local function offlineAward(name,week,rank)
 local key=offlineKey(name)
 local h=Store.load(key,{badges={guildTop3=0},applied={}})
 if (h.applied.guild or -1)>=week then return end
 h.badges.guildTop3=h.badges.guildTop3+1;h.applied.guild=week
 h.title={board='guild',rank=rank,hasTitle=true,expires=W.ends(week+1),claimed=false,week=week}
 Store.save(key,h)
end
function W.resolveOffline(name,id)
 local key=offlineKey(name);local source=Store.load(key,{badges={guildTop3=0},applied={}})
 local count=source.badges.guildTop3 or 0
 if count==0 then return end
 local h=honors(id);h.offlineApplied=h.offlineApplied or {}
 local applied=h.offlineApplied[key] or 0
 if count<=applied then return end
 h.badges.guildTop3=h.badges.guildTop3+count-applied;h.offlineApplied[key]=count
 local t=source.title
 if t and t.expires>now() then
  local titleKey=tostring(t.week)..':guild'
  if not h.titles[titleKey] then h.titles[titleKey]=C.copy(t) end
 end
 Store.save('honor_'..id,h)
end
function W.rotate()
 local d=db();local week=W.week()
 if d.week>=week then return end
 if not d.frozen then
  if W.beforeRotate then W.recovering=true;local ok,err=pcall(W.beforeRotate);W.recovering=false;if not ok then error(err) end end
  for player,session in pairs(sessions) do
   if session.alive and session.at<W.ends(d.week) and now()-session.at<=ONLINE_MAX_GAP_SECONDS and not player:isDead() then
    local character=W.roleId(player);local seconds=W.ends(d.week)-session.at
    if character and seconds>0 then
     local row=d.players[character] or {username=player:getUsername(),kills=0,seconds=0}
     row.seconds=row.seconds+seconds;row.accountId=row.accountId or W.bind(player)
     d.players[character]=row;session.at=W.ends(d.week)
    end
   end
  end
  if W.refreshGuilds then W.refreshGuilds(d.guilds) end
  d.frozen={week=d.week,kills=W.rank(d.players,'kills'),survival=W.rank(d.players,'seconds'),guild=W.rank(d.guilds,'reputation')}
  Store.save('weeks',d) -- Freeze first, before any permanent award.
 end
 local frozen=d.frozen
 for _,board in ipairs({'kills','survival','guild'}) do
  for _,row in ipairs(frozen[board]) do
   if board=='guild' and row.rank<=3 then
    local seen={}
    for _,id in ipairs(row.members or {}) do if not seen[id] then award(id,board,frozen.week,row.rank);seen[id]=true end end
    for _,name in ipairs(row.unresolved or {}) do offlineAward(name,frozen.week,row.rank) end
   elseif board~='guild' and row.rank<=10 then
    -- The leaderboard is character-ranked. Personal rewards retain the
    -- existing account-wide receipt: only the best-ranked character of this
    -- account can earn a reward in the same board/week.
    local account=row.accountId or W.accountForName(row.username)
    if not account and type(row.id)=='string' and row.id:sub(1,5)~='role_' then account=row.id end
    if account then award(account,board,frozen.week,row.rank,row.username) end
   end
  end
 end
 -- Crash during awards resumes the same frozen week; per-account markers
 -- prevent incrementing a badge twice. Never touch cumulative statistics.
 d.week=week;d.players={};d.guilds={};d.frozen=nil;Store.save('weeks',d);weeksDirty=false;invalidateWeeklyCache()
end
function W.deletePlayerRanking(username)
 local d=db()
 if d.broken then return false,'save_failed' end
 local id=roleId(username)
 local row=id and d.players[id]
 if row and d.frozen then return false,'settling' end
 if row then
  d.players[id]=nil
  local ok,err=pcall(Store.save,'weeks',d)
  if not ok then
   d.players[id]=row
   print('[WinterHome] failed to save weekly leaderboard removal: '..tostring(err))
   return false,'save_failed'
  end
  weeksDirty=false;invalidateWeeklyCache()
 end
 for player in pairs(sessions) do
  if player:getUsername()==username then sessions[player]=nil end
 end
 return row~=nil
end

function W.isDirty() return weeksDirty end
function W.flush()
 if not weeksDirty then return false end
 Store.save('weeks',db())
 weeksDirty=false
 return true
end
function W.kill(player)
 W.rotate();local id=W.roleId(player);if not id then return end
 local d=db();local p=d.players[id] or {username=player:getUsername(),kills=0,seconds=0}
 d.players[id]=p;p.username=player:getUsername();p.accountId=p.accountId or W.bind(player)
 p.kills=p.kills+1;weeksDirty=true;invalidateWeeklyCache()
end
function W.online(player,at)
 at=at or now();W.rotate()
 local id=W.roleId(player);if not id then return end
 local prior=sessions[player]
 if prior and at<prior.at then return end
 sessions[player]={at=at,alive=not player:isDead(),week=W.week(at)}
 if player:isDead() or not prior or not prior.alive or at-prior.at>ONLINE_MAX_GAP_SECONDS then return end
 local start=math.max(prior.at,W.ends(W.week(at)-1))
 local seconds=at-start;if seconds<=0 then return end
 local d=db();local p=d.players[id] or {username=player:getUsername(),kills=0,seconds=0}
 d.players[id]=p;p.seconds=p.seconds+seconds;p.username=player:getUsername()
 p.accountId=p.accountId or W.bind(player)
 if samplingOnline then onlineDirty=true else weeksDirty=true;invalidateWeeklyCache() end
end
function W.settleDeath(player,at)
 at=at or now()
 local id=W.roleId(player);if not id then W.rotate();return end
 local prior=sessions[player]
 if prior and at<prior.at then sessions[player]={at=prior.at,alive=false,week=W.week(prior.at)};W.rotate();return end
 local canCredit=prior and prior.alive and at-prior.at<=ONLINE_MAX_GAP_SECONDS
 local priorAt=prior and prior.at or nil
 if canCredit then
  local cur=db()
  if not cur.frozen and cur.week<W.week(at) and priorAt<W.ends(cur.week) then
   local oldSec=W.ends(cur.week)-priorAt
   if oldSec>0 then
    local p=cur.players[id] or {username=player:getUsername(),kills=0,seconds=0}
    cur.players[id]=p;p.seconds=p.seconds+oldSec;p.username=player:getUsername()
    p.accountId=p.accountId or W.bind(player)
    priorAt=W.ends(cur.week);weeksDirty=true;invalidateWeeklyCache()
   end
  end
 end
 sessions[player]={at=at,alive=false,week=W.week(at)}
 W.rotate()
 if not canCredit then return end
 local start=math.max(priorAt,W.ends(W.week(at)-1))
 local seconds=at-start;if seconds<=0 then return end
 local d=db();local p=d.players[id] or {username=player:getUsername(),kills=0,seconds=0}
 d.players[id]=p;p.seconds=p.seconds+seconds;p.username=player:getUsername()
 p.accountId=p.accountId or W.bind(player)
 weeksDirty=true;invalidateWeeklyCache()
end
-- Accumulate kill and survival counters in memory; flush on the leaderboard
-- persistence cadence. Rotation, guild reputation and admin deletes save immediately.
function W.sampleOnline(each,at,after)
 W.rotate();samplingOnline=true
 local ok,err=pcall(each,function(player)
  W.online(player,at)
  if after then after(player) end
 end)
 samplingOnline=false
 if onlineDirty then weeksDirty=true;onlineDirty=false;invalidateWeeklyCache() end
 if not ok then error(err) end
end
-- Called by the sole server reputation mutation API, with stable guild ID.
function W.reputation(guildId,amount,info,token)
 if not W.recovering then W.rotate() end;local d=db()
 local row=d.guilds[guildId] or {reputation=0,tokens={}}
 -- Existing week snapshots from before receipt deduplication may have no
 -- tokens field. Repair only a missing field; never overwrite unknown data.
 if row.tokens==nil then row.tokens={} end
 if type(row.tokens)~='table' then
  error('[WinterHome] invalid weekly guild receipt ledger '..tostring(guildId)..
    '; existing weekly data preserved')
 end
 if token and row.tokens[token] then return row.reputation end
 row.reputation=(tonumber(row.reputation) or 0)+amount
 for k,v in pairs(info or {}) do row[k]=v end
 if token then row.tokens[token]=true end
 d.guilds[guildId]=row;Store.save('weeks',d);weeksDirty=false;invalidateWeeklyCache();return row.reputation
end
local function equal(a,b)
 if type(a)~=type(b) then return false end
 if type(a)~='table' then return a==b end
 for k,v in pairs(a) do if not equal(v,b[k]) then return false end end
 for k in pairs(b) do if a[k]==nil then return false end end
 return true
end
function W.updateGuildInfo(id,info)
 W.rotate();local d=db();local row=d.guilds[id]
 if not row then return end
 local changed=false
 for key,value in pairs(info) do if not equal(row[key],value) then row[key]=value;changed=true end end
 if changed then Store.save('weeks',d);weeksDirty=false;invalidateWeeklyCache() end
end
function W.guildActivity(id)W.rotate();local row=db().guilds[id];return row and row.reputation or 0 end
local function buildSanitizedWeeklyBoard(records,field,isGuild)
 local ranked={}
 for id,record in pairs(records) do
  local value=record[field] or 0
  if value>0 then
   local row={}
   for k,v in pairs(record) do
    if k~='tokens' and k~='members' and k~='unresolved' and k~='accountId' then row[k]=v end
   end
   row.id=id;row.value=value;ranked[#ranked+1]=row
  end
 end
 table.sort(ranked,function(a,b)if a.value~=b.value then return a.value>b.value end return a.id<b.id end)
 local rank,previous=0,nil
 local top,byKey={},{}
 for i,row in ipairs(ranked) do
  if row.value~=previous then rank=i;previous=row.value end
  row.rank=rank
  if field=='seconds' then row.value=row.value/3600 end
  if i<=20 then top[#top+1]=row end
  if isGuild then
   if row.guildName then byKey[row.guildName]=row end
  else
   byKey[row.id]=row
  end
 end
 return {rows=top,byKey=byKey}
end
local function getWeeklyCache(d)
 if weeklyCache and weeklyCache.week==d.week then return weeklyCache end
 weeklyCache={
  week=d.week,
  weeklyKills=buildSanitizedWeeklyBoard(d.players,'kills',false),
  weeklySurvival=buildSanitizedWeeklyBoard(d.players,'seconds',false),
  weeklyGuild=buildSanitizedWeeklyBoard(d.guilds,'reputation',true),
 }
 return weeklyCache
end
function W.snapshot(player)
 W.rotate();local d=db();local id=W.roleId(player);local cached=getWeeklyCache(d);local boards={}
 local faction=MewrenGuild and MewrenGuild.playerFaction(player)
 local myGuild=faction and MewrenGuild.factionName(faction)
 boards.weeklyKills={rows=cached.weeklyKills.rows,selfRow=id and cached.weeklyKills.byKey[id] or nil,status='ready',viewerHasGuild=true}
 boards.weeklySurvival={rows=cached.weeklySurvival.rows,selfRow=id and cached.weeklySurvival.byKey[id] or nil,status='ready',viewerHasGuild=true}
 boards.weeklyGuild={rows=cached.weeklyGuild.rows,selfRow=myGuild and cached.weeklyGuild.byKey[myGuild] or nil,status='ready',viewerHasGuild=myGuild~=nil}
 return boards,id and W.honor(player) or nil
end
function W.titleDefinition(board,rank)
 local cfg=require('WinterHome/WH_Config').reload()
 return require('WinterHome/WH_TitleDefinitions').get(cfg.titles,board,rank)
end
function W.honorVersion(player)
 local id=W.bind(player)
 return id,id and honors(id).seq
end
function W.honorForId(id)
 if not id then return nil end
 local h=C.copy(honors(id))
 h.revision=h.seq;h.applied=nil;h.seq=nil;h.offlineApplied=nil;h.week=W.week()
 for key,t in pairs(h.titles) do
  if t.expires<=now() then h.titles[key]=nil
  else local d=W.titleDefinition(t.board,t.rank);if d then t.name=d.name;t.color=C.copy(d.color);t.color.a=1;t.enabled=d.enabled;t.bonus=d.bonus end end
 end
 local key=h.equipped.title
 if key and (not h.titles[key] or h.titles[key].revoked) then h.equipped={} end
 return h
end
function W.honor(player)
 local h=W.honorForId(W.bind(player))
 if not h then return nil end
 -- The account owns badges/titles, but only the ranked character may collect
 -- a personal currency prize into that character's existing wallet.
 local user=player:getUsername()
 for key,t in pairs(h.titles) do
  if t.recipientRole and not t.claimed and t.recipientRole~=user then h.titles[key]=nil end
 end
 return h
end
function W.publicHonorForId(id)
 local h=W.honorForId(id);if not h then return nil end
 local out={badges=h.badges,equipped={},titles={}}
 local key=h.equipped.title;local t=key and h.titles[key]
 if t and not t.revoked and t.claimed and (t.board=='special' or t.rank<=3) then
  out.equipped.title=key;out.titles[key]={board=t.board,rank=t.rank,claimed=true,expires=t.expires,name=t.name,color=t.color,enabled=t.enabled,bonus=t.bonus}
 end
 return out
end
function W.publicHonor(player)return W.publicHonorForId(W.bind(player)) end
function W.equip(player,key,category)
 local id=W.bind(player);if not id or type(key)~='string' then return false,'invalid_request' end
 if category and category~='title' then return false,'invalid_request' end
 local h=honors(id)
 if key=='' then return false,'invalid_request' end
 local t=h.titles[key]
 if not t or t.revoked or not t.claimed or (t.board~='special' and t.rank>3) or t.expires<=now() then return false,'title_unavailable' end
 local definition=W.titleDefinition(t.board,t.rank)
 if not definition or not definition.enabled then return false,'title_unavailable' end
 if h.equipped.title==key then return true,'equipped' end
 h.equipped={title=key};Store.save('honor_'..id,h)
 if WinterHomeChatTitlesServer then WinterHomeChatTitlesServer.changed(id,h,player) end
 return true,'equipped'
end
-- Only the server-authenticated admin role may inspect/grant/revoke titles.
function W.isTitleAdmin(player)
 return player and player.getAccessLevel and tostring(player:getAccessLevel()):lower()=='admin' or false
end
function W.adminTitles(player,username)
 if not W.isTitleAdmin(player) then return false,'admin_required' end
 if type(username)~='string' or #username==0 or #username>128 then return false,'invalid_request' end
 local id=W.accountForName(username)
 if not id then return false,'target_not_found' end
 local h=W.honorForId(id);local rows={}
 for key,t in pairs(h.titles) do
  if (t.board=='special' or t.rank<=3) and not t.revoked then rows[#rows+1]={key=key,name=t.name,board=t.board,rank=t.rank,equipped=h.equipped.title==key} end
 end
 table.sort(rows,function(a,b)return a.key<b.key end)
 local catalog={}
 for _,board in ipairs({'kills','survival','guild','special'})do
  local configured=require('WinterHome/WH_Config').reload().titles
  local count=board=='special' and #(configured and configured.special or require('WinterHome/WH_TitleDefinitions').special) or 3
  for rank=1,count do
   local d=W.titleDefinition(board,rank)
   if d then
    local owned=false
    for _,t in pairs(h.titles)do if t.board==board and t.rank==rank and t.claimed and not t.revoked then owned=true;break end end
    catalog[#catalog+1]={board=board,rank=rank,name=d.name,enabled=d.enabled,owned=owned}
   end
  end
 end
 return true,'admin_titles',rows,catalog
end
function W.grantTitle(player,username,board,rank)
 if not W.isTitleAdmin(player) then return false,'admin_required' end
 if type(username)~='string' or #username==0 or #username>128
  or (board~='kills' and board~='survival' and board~='guild' and board~='special')
  or type(rank)~='number' or rank~=math.floor(rank) or rank<1
  or (board~='special' and rank>3) or rank>64 then return false,'invalid_request' end
 local id=W.accountForName(username)
 if not id then return false,'target_not_found' end
 local d=W.titleDefinition(board,rank)
 if not d or not d.enabled then return false,'title_unavailable' end
 local h=honors(id)
 for key,t in pairs(h.titles)do
  if t.board==board and t.rank==rank and t.claimed and not t.revoked and t.expires>now() then return true,'title_already_added',key end
 end
 -- Separate from weekly entitlements: no badges, ranking receipt, currency or
 -- auto-equip. Ranking titles keep weekly expiry; specials are permanent.
 local special=board=='special'
 local key=special and ('admin:special:'..tostring(rank)) or ('admin:'..tostring(W.week())..':'..board..':'..tostring(rank))
 h.titles[key]={board=board,rank=rank,hasTitle=true,claimed=true,expires=special and 253402300799 or W.ends(W.week()),adminGrant={by=player:getUsername(),at=now()}}
 Store.save('honor_'..id,h)
 return true,'title_added',key
end
-- Server-authoritative system title grant (e.g. Survivor Handbook V3.2 permanent commemorative title, bonus=0).
function W.grantSystemTitle(player, board, rank, sourceKey)
 if not player or board ~= 'special' or type(rank) ~= 'number' or rank ~= math.floor(rank) or rank < 1 or rank > 64 then
  return false, 'invalid_request'
 end
 local id = W.account(player)
 if not id then return false, 'target_not_found' end
 local d = W.titleDefinition(board, rank)
 if not d or not d.enabled then return false, 'title_unavailable' end
 local h = honors(id)
 for key, t in pairs(h.titles) do
  if t.board == board and t.rank == rank and t.claimed and not t.revoked and t.expires > now() then
   return true, 'title_already_added', key
  end
 end
 local key = 'system:special:' .. tostring(rank)
 h.titles[key] = { board = board, rank = rank, hasTitle = true, claimed = true, expires = 253402300799, systemGrant = { source = tostring(sourceKey or 'handbook'), at = now() } }
 Store.save('honor_' .. id, h)
 return true, 'title_added', key
end
function W.removeTitle(player,username,key)
 if not W.isTitleAdmin(player) then return false,'admin_required' end
 if type(username)~='string' or #username==0 or #username>128 or type(key)~='string' or #key>64 then return false,'invalid_request' end
 local id=W.accountForName(username)
 if not id then return false,'target_not_found' end
 local h=honors(id);local t=h.titles[key]
 if not t or (t.board~='special' and t.rank>3) or t.expires<=now() then return false,'title_unavailable' end
 if t.revoked then return true,'title_already_removed' end
 -- Keep the entitlement/payment receipt so revocation never reissues currency.
 -- Its tombstone also prevents an unclaimed title returning through claimAll.
 t.revoked={at=now(),by=player:getUsername()}
 if h.equipped.title==key then h.equipped={} end
 Store.save('honor_'..id,h)
 if WinterHomeChatTitlesServer then WinterHomeChatTitlesServer.changed(id,h) end
 return true,'title_removed'
end
-- Unconfigured currency remains explicit and blocks payment; no invented amount.
-- Ambiguous external payments are locked for operator reconciliation.
function W.claim(player,key,amount,currency)
 local id=W.bind(player);if not id then return false,'identity_pending' end
 if type(key)~='string' then return false,'invalid_request' end
 local h=honors(id);local t=h.titles[key]
 if not t or t.expires<=now() then return false,'expired' end
 if t.recipientRole and t.recipientRole~=player:getUsername() then return false,'character_only' end
 if t.claimed and not t.currencyUnconfigured then return false,'already_claimed' end
 if amount==nil then t.claimed=true;t.currencyUnconfigured=true;t.pending=nil;Store.save('honor_'..id,h);return true,'currency_unconfigured' end
 if type(amount)~='number' or amount<0 or amount~=math.floor(amount) then return false,'reward_unconfigured' end
 local m=YeseMarketServer
 currency=currency or 'YeseMarket'
 if currency~='YeseMarket' and currency~='MewCoins' then return false,'reward_unconfigured' end
 local mew=currency=='MewCoins'
 if amount>0 then
  local okCur,cur=pcall(require,'Core/WH_Currency')
  if not okCur or type(cur)~='table' or type(cur.credit)~='function' then return false,'market_unavailable' end
  local user=player:getUsername()
  if not t.recipientRole then
   t.recipientRole=user
   Store.save('honor_'..id,h)
  end
  local receiptId='wh_honor:'..tostring(id)..':'..tostring(key)..':'..tostring(currency)
  local cid=mew and 'mew_coins' or 'coins'
  local paid=false
  if type(cur.lookupReceipt)=='function' then
   local okL,st=pcall(cur.lookupReceipt,player,receiptId)
   if okL and st=='done' then paid=true end
  end
  if not paid then
   if not mew and m and m.CoinRoom and m.CoinRoom(player)<amount then return false,'market_unavailable' end
   local okCall,okPaid=pcall(cur.credit,player,cid,amount,'WinterHome weekly '..key,receiptId)
   if okCall and okPaid==true then
    paid=true
   elseif type(cur.lookupReceipt)=='function' then
    local okL,st=pcall(cur.lookupReceipt,player,receiptId)
    if okL and st=='done' then paid=true end
   end
   if not paid then return false,'market_unavailable' end
  end
 end
 t.claimed=true;t.currencyUnconfigured=nil;t.pending=nil;Store.save('honor_'..id,h)
 if m and m.SendPlayerState then pcall(m.SendPlayerState,player) end
 return true
end
return W
