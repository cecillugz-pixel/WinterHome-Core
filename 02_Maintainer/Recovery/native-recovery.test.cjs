'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs');
const api=require('./character-recovery.js');
const t=1793797224,week=2965,id='76561198090000666',sourceKey='contribution_guild_1_'+id,targetKey='contribution_roles_guild_1';
const rk=n=>Buffer.from(n).toString('hex');
const balance=(total,available,weekly=0)=>({total,available,weekly,week});
function fixture(){
 const g={guild:'NativeGuild',guildId:'guild_1',members:['e2e_alpha','e2e_beta'],donations:{},contributions:{[id]:balance(200,150,20)},
  characterIndex:{users:{}},characterKeys:{},ledgers:{[sourceKey]:{seq:2,value:balance(200,150,20),poolRevision:0,characterSchema:2,characters:{}},[targetKey]:{seq:4,users:{},characterSchema:2,value:{},characters:{}}}};
 for(const [name,total,available]of [['e2e_alpha',30,17],['e2e_beta',20,11]]){
  g.characterIndex.users[name]={username:name,key:targetKey};g.characterKeys[name]=rk(name);
  g.ledgers[targetKey].characters[rk(name)]={username:name,value:balance(total,available),revision:1,sources:{},requests:{}};
 }
 const name='contributions-'+t+'-g1-p1.json';
 return {[name]:g,['contributions-'+t+'-index.json']:{accountVersion:2,recoveryVersion:3,kind:'guild-contribution-diagnostics',serverTime:t,files:[name]}};
}
let files=fixture(),r=api.build(files);assert.equal(r.entries.length,0);assert.equal(r.review.length,1);assert.equal(r.review[0].remaining.available,150,'orphan pool must be listed with no Steam map');
const overrides={[sourceKey]:[{username:'e2e_alpha',total:120,available:90,weekly:10},{username:'e2e_beta',total:80,available:60,weekly:10}]};
r=api.build(files,overrides);assert.equal(r.entries.length,2);assert.equal(r.review.length,0);
assert.deepEqual(r.changes.map(c=>c.after.available),[107,71]);assert.equal(r.entries[1].expectedPoolRevision,1);assert.equal(r.entries[1].expectedPool,'80:60:10:2965:');
assert(r.entries.every(e=>e.targetKey===targetKey&&e.sourceKey===sourceKey&&e.steamId===undefined));
const partial=api.build(files,{[sourceKey]:[{username:'e2e_alpha',total:100,available:75,weekly:0}]});assert.equal(partial.review[0].remaining.available,75);
assert.throws(()=>api.build(files,{[sourceKey]:[{username:'e2e_alpha',total:200,available:151,weekly:0}]}),/超过/);
assert.throws(()=>api.build(files,{[sourceKey]:[{username:'unknown',total:10,available:10,weekly:0}]}),/角色/);
// New canonical ledgers may have no raw ModData mirror and remain visible.
files=fixture();delete Object.values(files).find(v=>v.guild).contributions[id];assert.equal(api.build(files).review[0].remaining.available,150);
// A pending debit is resumed, rather than debited again. Preserve new income.
files=fixture();const g=Object.values(files).find(v=>v.guild),request=r.entries[0];
g.ledgers[sourceKey].value=balance(80,60,10);g.ledgers[sourceKey].poolRevision=1;
g.ledgers[sourceKey].characterTransfers={[request.token]:{status:'debited',request,week}};
let pending=api.build(files);assert.equal(pending.entries[0].token,request.token);assert.equal(pending.changes[0].after.available,107);assert.equal(pending.review[0].remaining.available,60);
// If the credit committed before interruption, preview must not add it twice.
g.ledgers[targetKey].characters[rk('e2e_alpha')].value=balance(150,107,10);
g.ledgers[targetKey].characters[rk('e2e_alpha')].transfers={[sourceKey+':'+request.token]:{signature:'persisted receipt'}};
pending=api.build(files);assert.equal(pending.changes[0].after.available,107);
if(process.argv[2]){fs.mkdirSync('work',{recursive:true});fs.writeFileSync(process.argv[2],JSON.stringify({sourceId:id,requests:r.entries}));}
console.log('PASS native recovery: no identity map, orphan pools, explicit partial/multi-role splits, separate existing accounts, guarded amounts, pending debit/credit replay');
files=fixture();const historical=Object.values(files).find(v=>v.guild);
historical.contributions['legacy_'+rk('e2e_alpha')]=balance(40,30);
let h=api.build(files);assert.equal(h.historicalSources.length,1);assert.equal(h.entries.length,0,'independent source requires explicit confirmation');
const selected=h.historicalSources[0];
h=api.build(files,{...overrides,[selected.choiceKey]:[selected.key]});assert.equal(h.entries.length,3);assert.equal(h.changes.at(-1).after.available,137);
// Previously imported role snapshots must not be offered again as shared pools.
historical.ledgers['contribution_guild_1_legacy_'+rk('e2e_alpha')]={value:balance(40,30)};
historical.ledgers[targetKey].characters[rk('e2e_alpha')].sources={['legacy:'+('legacy_'+rk('e2e_alpha'))]:{signature:api.signature(balance(40,30))}};
assert.equal(api.build(files).historicalSources.length,0);assert.equal(api.build(files).pools.length,1,'raw role snapshot is never a second transferable pool');
if(process.argv[2])fs.writeFileSync(process.argv[2]+'.history.json',JSON.stringify({sourceId:id,requests:h.entries,history:true}));
console.log('PASS historical role snapshots: explicit independent-source confirmation, guarded source import, applied aliases never reoffered as transferable funds');
module.exports={fixture,sourceKey,targetKey};

files=fixture();const numbered=Object.values(files).find(v=>v.guild);
numbered.members.push('1234');numbered.contributions['1234']=balance(100,80);
assert.equal(api.build(files).pools.length,1,'numeric character login is not a Steam shared pool');
assert(api.build(files).historicalSources.some(s=>s.username==='1234'));
console.log('PASS numeric character login1234 remains a native role source, never classified as a Steam shared wallet');
