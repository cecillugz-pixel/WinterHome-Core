'use strict';
const assert=require('node:assert/strict');const api=require('./character-recovery.js');
const id='76561198000000011',day=20761,week=2965,t=1793797224;
const value=(total,available=total,weekly=0)=>({total,available,weekly,week,donationDay:day});
function fixture({names=['role'],pool=value(170,170,30),donations={role:day},sources={},mirror}={}){
 const identities=Object.fromEntries(names.map(n=>[n,id]));const characters={};for(const n of names)characters[api.legacyKey(n).slice(7)]={username:n,steamId:id,value:value(0,0,0),revision:0,requests:{},sources:{}};
 const ledger={seq:4,characterSchema:2,poolRevision:0,value:pool,characters};if(mirror)ledger.migrationMirror={value:mirror};
 const g={guild:'TestGuild',guildId:'guild_1',members:names,donations,donationReceipts:{[id]:{day}},contributions:{[id]:pool,...sources},ledgers:{['contribution_guild_1_'+id]:ledger}};
 const files={};for(const at of [t-100,t]){const name='contributions-'+at+'-g1-p1.json';files[name]=JSON.parse(JSON.stringify(g));files['contributions-'+at+'-index.json']={schemaVersion:1,accountVersion:2,kind:'guild-contribution-diagnostics',serverTime:at,identities,files:[name]};}
 return {files,g,latest:files['contributions-'+t+'-g1-p1.json']};
}
let f=fixture(),original=JSON.stringify(f.files),r=api.build(f.files);assert.equal(r.entries.length,1);assert.equal(r.entries[0].pool.available,170);assert.equal(r.changes[0].after.available,170);assert.equal(JSON.stringify(f.files),original);assert.equal(r.approved,false);
f=fixture({names:['alpha','beta'],pool:value(10,10,10),donations:{alpha:day,beta:day-1},sources:{[api.legacyKey('alpha')]:value(190,180,20),[api.legacyKey('beta')]:value(190,190,20)}});r=api.build(f.files);assert.equal(r.entries.length,3);assert.equal(r.changes.filter(c=>c.username==='alpha').at(-1).after.available,190);assert.equal(r.changes.find(c=>c.username==='beta').after.available,190);
f=fixture({names:['alpha','beta'],pool:value(180,150,30),donations:{alpha:day-1,beta:day-1},sources:{[api.legacyKey('beta')]:value(140,100,20)}});r=api.build(f.files);assert.equal(r.entries.length,0);assert.equal(r.review[0].remaining.available,150);
f=fixture({pool:value(120,80,30),mirror:value(120,90,30)});r=api.build(f.files);assert.equal(r.entries.length,1);assert.equal(r.entries[0].pool.available,80);assert.equal(r.notices.length,1);
f=fixture({pool:value(30,0,10)});r=api.build(f.files);assert.equal(r.entries[0].pool.available,0);assert.equal(r.changes[0].after.total,30);
f=fixture({names:['alpha','beta','gamma'],pool:value(10,10,10),donations:{alpha:day,beta:day-1,gamma:day-1}});f.latest.ledgers['contribution_guild_1_'+id].characters[api.legacyKey('alpha').slice(7)].requests['donation_guild_1_'+id+'_'+day]={signature:'previous approved transfer'};r=api.build(f.files);assert.equal(r.entries.length,0);assert.equal(r.review[0].remaining.available,10);
f=fixture();delete f.files['contributions-'+t+'-g1-p1.json'];assert.throws(()=>api.build(f.files),/缺少/);
// Two current authentication IDs can reference the same historical storage.
// Neither one's login may make the shared evidence look like a sole-role pool.
f=fixture({names:['alpha','beta'],pool:value(180,150,30),donations:{alpha:day-1,beta:day-1}});
for(const [name,part]of Object.entries(f.files)){
 if(name.endsWith('-index.json'))part.identities.beta='76561198000000022';
 else part.characterIndex={users:{alpha:{username:'alpha',key:'contribution_guild_1_'+id,legacyId:id},beta:{username:'beta',key:'contribution_guild_1_'+id,legacyId:id}}};
}
r=api.build(f.files);assert.equal(r.entries.length,0);assert.equal(r.review[0].remaining.available,150);
assert.equal(api.legacyKey('中文'), 'legacy_4e2d6587');
console.log('PASS offline planner: full-pool conservation, distinct roles, guarded independent sources, ambiguity retained, canonical mirror balance, spending retained, donation proof replay guard, missing-part rejection, UTF-16 role encoding, immutable inputs');
module.exports={fixture};
