local root=assert(io.popen("find . -path '*/shared/MewrenCharacterPanel/MCP_Bonuses.lua' -print")):read('*l'):gsub('/shared/MewrenCharacterPanel/MCP_Bonuses.lua','')
package.path=root..'/shared/?.lua;'..root..'/server/?.lua;'..root..'/client/?.lua;'..package.path
local B=require 'MewrenCharacterPanel/MCP_Bonuses'
local function eq(a,b)assert(a==b,tostring(a)..' ~= '..tostring(b))end
local function approx(a,b)assert(math.abs(a-b)<0.00000001)end
local clock=1000
function getTimestamp()return clock end
function isClient()return false end
function isServer()return true end
local callbacks={}
Events={OnClientCommand={Add=function(fn)callbacks[#callbacks+1]=fn end}}
local player={getUsername=function()return 'owner' end}
-- Read live source data. The title catalog is deliberately absent: display
-- cannot enumerate nine titles, ranks, names or default board definitions.
local guild={bonus=.09,name='native guild'}
MewrenGuildServer={characterBonus=function(p)eq(p,player);return guild end}
local runtime={xp=.04,damage=0,endurance=0}
WinterHomeTitleEffects={forPlayer=function(p)eq(p,player);return runtime end}
local h={equipped={title='never_seen_before'},titles={never_seen_before={claimed=true,name='new custom title',rank=42,expires=1100}}}
WinterHomeProgress={honor=function()return h end}
local S=require 'MewrenCharacterPanel/MCP_BonusServer'
local snap=S.snapshot(player);local rows=B.aggregate(snap.contributions,clock)
eq(#rows,1);approx(rows[1].value,.13);eq(B.format(rows[1]),'+13%');eq(#rows[1].sources,2)
eq(rows[1].scope,'active_skills')
-- A future title returns a new, actually applied runtime field. Register only
-- display metadata: no panel code or known-title list needs to change.
B.registerStat('future_resistance',{label='Future resistance',unit='percent',scope='cold'})
runtime.future_resistance=.075
rows=B.aggregate(S.snapshot(player).contributions,clock);eq(#rows,2)
eq(rows[2].stat,'future_resistance');eq(B.format(rows[2]),'+7.5%')
runtime.xp=0;runtime.damage=.05
rows=B.aggregate(S.snapshot(player).contributions,clock);approx(rows[1].value,.09);eq(rows[2].stat,'damage')
-- Revoking/unequipping/expiry removes effects in the source engine; display
-- consumes the new runtime result, and known expiry also removes stale DTOs.
local before=S.snapshot(player);clock=1101
rows=B.aggregate(before.contributions,clock);eq(#rows,1);approx(rows[1].value,.09)
h.equipped={};runtime={};guild=nil
rows=B.aggregate(S.snapshot(player).contributions,clock);eq(#rows,0)
-- Extensible non-title system, provider-key replacement, independent scopes,
-- signed flat bonuses and multiplicative combinations.
B.registerProvider('specialization',function()return {{stat='xp',value=.02},{stat='future_flat',value=-2,unit='flat',label='Weight'}}end)
B.registerProvider('specialization',function()return {{stat='xp',value=.03},{stat='future_flat',value=-2,unit='flat',label='Weight'}}end)
rows=B.aggregate(S.snapshot(player).contributions,clock);eq(#rows,2);approx(rows[1].value,.03);eq(B.format(rows[2]),'-2')
B.registerStat('multi',{unit='percent',stack='multiply'})
local a=B.normalize({stat='multi',value=.1},'a');local b=B.normalize({stat='multi',value=.2},'b')
approx(B.aggregate({a,b},clock)[1].value,.32)
local scoped=B.aggregate({B.normalize({stat='other',value=.1,scope='melee'},'a'),B.normalize({stat='other',value=.2,scope='ranged'},'b')},clock);eq(#scoped,2)
eq(B.normalize({stat='bad',value=0/0},'a'),nil);eq(B.normalize({stat='bad',value=math.huge},'a'),nil)
B.registerProvider('broken',function()error('source unavailable')end)
snap=S.snapshot(player);eq(#snap.unavailable,1);assert(#snap.contributions>0)
-- Native XP, traits, profession and book getters must never be called.
function player:getXp()error('native XP read forbidden')end
function player:getCharacterTraits()error('native trait read forbidden')end
function player:getDescriptor()error('native profession read forbidden')end
S.snapshot(player)
-- Requests are self-only: forged username/amounts have no effect; numeric IDs
-- are correlated and requests are rate limited per authenticated character.
local sent={}
function sendServerCommand(target,module,cmd,args)sent[#sent+1]={target,args}end
S.command(B.MODULE,'bonuses',player,{requestId=1,username='victim',value=999})
eq(#sent,1);eq(sent[1][1],player);eq(sent[1][2].username,'owner')
S.command(B.MODULE,'bonuses',player,{requestId=2});eq(#sent,1)
clock=1104;S.command(B.MODULE,'bonuses',player,{requestId=3});eq(#sent,2)
S.command(B.MODULE,'bonuses',player,{requestId='x'});eq(#sent,2)
print('PASS authoritative source aggregation; dynamic titles/new effect fields; sum/multiply/scope/flat; expiry; provider isolation; native exclusion; self-only correlated and throttled server requests')
-- Execute the exact exported guild adapter against membership/ledger fixtures.
local f=assert(io.open(root..'/server/MewrenGuild/MewrenGuild_Backend.lua'))
local source=f:read('*a');f:close()
local body=assert(source:match('(function S.characterBonus.-)\nlocal function guildInfo'))
local registry={pendingCreates={}};local faction={name='renamed guild'};local metadata={reputation=10700}
local env={S={},G={username=function()return 'owner'end,playerFaction=function()return faction end,factionName=function(f)return f.name end,bonus=function(rep)eq(rep,10700);return 9 end},db=function()return registry end,meta=function(f)return metadata end}
assert(load(body,'guild adapter','t',setmetatable(env,{__index=_G})))()
approx(env.S.characterBonus(player).bonus,.09);eq(env.S.characterBonus(player).name,'renamed guild')
registry.pendingCreates.owner=true;eq(env.S.characterBonus(player),nil)
registry.pendingCreates.owner=nil;faction=nil;eq(env.S.characterBonus(player),nil)
print('PASS production guild adapter: actual reputation bonus, rename, pending creation and no membership')
