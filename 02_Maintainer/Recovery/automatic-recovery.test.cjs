'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs');
const api=require('./character-recovery.js'),{fixture,sourceKey,targetKey}=require('./native-recovery.test.cjs');
const rk=n=>Buffer.from(n).toString('hex'),week=2965;
const value=(total,available,weekly=0)=>({total,available,weekly,week});
function automaticFixture(){
 const files=fixture(),g=Object.values(files).find(v=>v.guild);
 g.ledgers[sourceKey].contributionRecovery={sources:{
  'username:e2e_alpha':{signature:api.signature(value(120,90,10)),mode:'add'},
  'username:e2e_beta':{signature:api.signature(value(80,60,10)),mode:'add'}}};
 return files;
}
let files=automaticFixture(),r=api.build(files);
assert.equal(r.entries.length,2,'automatically split exactly recorded per-role portions');assert.equal(r.review.length,0);
assert.deepEqual(r.changes.map(c=>c.after.available),[107,71]);
const roleId='76561198090000888',roleSource='contribution_guild_1_'+roleId;
files=automaticFixture();let g=Object.values(files).find(v=>v.guild);
g.contributions[roleId]=value(0,0);
g.ledgers[roleSource]={seq:2,value:value(0,0),characterSchema:2,characters:{[rk('e2e_alpha')]:{username:'e2e_alpha',value:value(40,30,5),revision:3,sources:{},requests:{}}}};
r=api.build(files);assert.equal(r.entries.length,3);assert.equal(r.accounts.length,2);assert.equal(r.accounts.find(a=>a.username==='e2e_alpha').after.available,137);assert.equal(r.entries[0].sourceRole,rk('e2e_alpha'));assert.equal(r.changes.at(-2).after.available,137);
// Each export time is a snapshot of the same accounts, not a separate deposit.
const newest=Object.values(files).find(v=>v.kind),oldTime=newest.serverTime-100;
files['contributions-'+oldTime+'-g1-p1.json']=JSON.parse(JSON.stringify(g));
files['contributions-'+oldTime+'-index.json']={...newest,serverTime:oldTime,files:['contributions-'+oldTime+'-g1-p1.json']};
assert.equal(api.build(files).entries.length,3,'repeated history snapshots are not summed');
if(process.argv[2])fs.writeFileSync(process.argv[2],JSON.stringify({sourceId:'76561198090000666',requests:r.entries,historicalRoles:[{id:roleId,username:'e2e_alpha',value:value(40,30,5),revision:3}],expected:[137,71]}));
// Old named/encoded aliases are one role source, automatically added to the
// clearly new donation account; the current spent portion remains spent.
files=fixture();g=Object.values(files).find(v=>v.guild);g.ledgers[sourceKey].value=value(0,0);g.contributions['76561198090000666']=value(0,0);
const current=g.ledgers[targetKey].characters[rk('e2e_alpha')];current.value={...value(10,3,10),donationDay:20761};
const old={...value(100,80,5),week:week-1};g.contributions.e2e_alpha=old;g.contributions['legacy_'+rk('e2e_alpha')]=old;
r=api.build(files);assert.equal(r.entries.length,1);assert.equal(r.entries[0].mode,'allocate_character');assert.equal(r.changes[0].after.available,83);assert.equal(r.changes[0].after.weekly,10);
if(process.argv[2])fs.writeFileSync(process.argv[2]+'.independent.json',JSON.stringify({sourceId:'76561198090000666',requests:r.entries,sourceValue:value(0,0),targets:[{username:'e2e_alpha',value:current.value},{username:'e2e_beta',value:value(20,11)}],rawSources:{e2e_alpha:old,['legacy_'+rk('e2e_alpha')]:old},expected:[83,11]}));
// Unknown shared ownership is never resolved by copying all money to each alt.
assert.equal(api.build(fixture()).entries.length,0);assert.equal(api.build(fixture()).review.length,1);
// Direct historical name mapping is only an offline ownership hint; it does
// not require invoking any Steam authentication service.
files=fixture();Object.values(files).find(v=>v.kind).identities={e2e_alpha:'76561198090000666'};
r=api.build(files);assert.equal(r.entries.length,1);assert.equal(r.entries[0].username,'e2e_alpha');assert.equal(r.entries[0].pool.available,150);
console.log('PASS automatic recovery: role-name ledger accumulation, receipt-based multi-role pool split, old aliases deduped, current spending/weekly retained, duplicate export snapshots ignored, no amount inputs');
module.exports={automaticFixture};
