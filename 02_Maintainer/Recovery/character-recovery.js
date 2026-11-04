/* Offline only. Existing R17/R18 allocate_character API; no networking/state writes. */
(function(root){
'use strict';
const clone=v=>JSON.parse(JSON.stringify(v));
const own=(o,k)=>o&&Object.prototype.hasOwnProperty.call(o,k)?o[k]:undefined;
const n=v=>v==null?0:(Number.isSafeInteger(v)&&v>=0?v:(()=>{throw Error('Invalid non-negative ledger amount');})());
const legacy=name=>'legacy_'+name.split('').map(c=>c.charCodeAt(0).toString(16).padStart(2,'0')).join('');
const roleKey=name=>legacy(name).slice(7);
const sig=v=>{v=v||{};return [n(v.total),n(v.available),n(v.weekly),v.week===false?'':(v.week??''),v.donationDay===false?'':(v.donationDay??'')].join(':');};
const positive=v=>v&&(n(v.total)>0||n(v.available)>0);
const normalized=(v,week)=>{v=clone(v||{});v.total=n(v.total);v.available=n(v.available);v.weekly=n(v.weekly);if(v.week!==week){v.week=week;v.weekly=0;}return v;};
const basename=s=>s.replace(/\\/g,'/').split('/').pop();
function load(files){
 const indexes=[];
 for(const [name,value]of Object.entries(files)){
  if(/^contributions-\d+(?:-\d+)?-index\.json$/.test(name)&&value.kind==='guild-contribution-diagnostics')indexes.push({name,value});
 }
 indexes.sort((a,b)=>a.value.serverTime-b.value.serverTime||Number((a.name.match(/^contributions-\d+(?:-(\d+))?-index/)||[])[1]||1)-Number((b.name.match(/^contributions-\d+(?:-(\d+))?-index/)||[])[1]||1));
 if(!indexes.length)throw Error('没有找到完整贡献诊断 index.json');
 const newest=indexes[indexes.length-1];if(newest.value.accountVersion!==2)throw Error('请使用更新到 R17/R18 后导出的最新完整诊断');
 function guilds(index){
  const result=new Map();
  for(const path of index.files){
   const part=own(files,basename(path));if(!part)throw Error('诊断不完整，缺少 '+basename(path));
   let g=result.get(part.guild);if(!g){g=clone(part);g.contributions={};g.ledgers={};result.set(part.guild,g);}
   if(g.guildId!==part.guildId)throw Error('同一公会标识不一致');
   for(const section of ['contributions','ledgers'])for(const [key,v]of Object.entries(part[section]||{})){
    const prior=own(g[section],key);
    if(prior&&JSON.stringify(prior)!==JSON.stringify(v))throw Error('同一次导出出现冲突记录：'+part.guild);
    Object.defineProperty(g[section],key,{value:clone(v),enumerable:true,writable:true,configurable:true});
   }
  }
  return result;
 }
 const history=indexes.map(x=>({at:x.value.serverTime,guilds:guilds(x.value)}));
 return {index:newest.value,guilds:history[history.length-1].guilds,history};
}
function build(files,overrides={}){
 const data=load(files),week=Math.floor((Math.floor((data.index.serverTime+28800)/86400)-4)/7);
 const identities=data.index.identities||{},groups=new Map(),entries=[],changes=[],review=[],notices=[];
 for(const [name,id]of Object.entries(identities)){
  if(typeof id!=='string'||!/^\d{17}$/.test(id))continue;
  if(!groups.has(id))groups.set(id,[]);groups.get(id).push(name);
 }
 function sources(g,name,id,saved,row){
  const k=legacy(name),list=[];
  function add(key,value){if(positive(value))list.push({key,value,signature:sig(value),pooled:!!own(saved.contributionRecovery?.sources,key),applied:!!own(row?.sources,key)});}
  add('username:'+name,own(g.contributions,name));add('legacy:'+k,own(g.contributions,k));
  add('legacy-ledger:'+k,own(g.ledgers,'contribution_'+g.guildId+'_'+k)?.value);
  return list;
 }
 function stable(g,source){
  const signatures=new Set(),times=new Set();
  for(const snapshot of data.history){
   const old=snapshot.guilds.get(g.guild);if(!old)continue;
   const prefix=source.key.split(':')[0],key=source.key.slice(prefix.length+1);
   const value=prefix==='legacy-ledger'?own(old.ledgers,'contribution_'+g.guildId+'_'+key)?.value:own(old.contributions,key);
   if(positive(value)){signatures.add(sig(value));times.add(snapshot.at);}
  }
  return signatures.size===1&&signatures.has(source.signature)&&times.size>=2;
 }
 function apply(g,id,saved,name,selected,debit,token,why){
  const key=roleKey(name),existing=own(saved.characters,key);
  if(existing&&(existing.username!==name||existing.steamId!==id))throw Error('角色所有权冲突');
  if(own(existing?.requests,token))return false;
  const before=normalized(existing?.value,week),pool=saved.value||own(g.contributions,id)||{};
  if(debit.total>n(pool.total)||debit.available>n(pool.available)||debit.weekly>normalized(pool,week).weekly)throw Error('共享余额不足');
  if(!selected.length&&!debit.total&&!debit.available&&!debit.weekly)return false;
  const request={accountVersion:2,mode:'allocate_character',guild:g.guild,guildId:g.guildId,username:name,steamId:id,
   expectedRoleRevision:n(existing?.revision),expectedPoolRevision:n(saved.poolRevision),expectedRole:sig(before),expectedPool:sig(pool),
   pool:debit,sources:selected.map(s=>({key:s.key,signature:s.signature,weekly:s.value.week===week?n(s.value.weekly):0})),token,reason:why};
  const after=clone(before);after.total+=debit.total;after.available+=debit.available;after.weekly+=debit.weekly;
  for(const s of request.sources){const source=selected.find(x=>x.key===s.key);after.total+=n(source.value.total);after.available+=n(source.value.available);after.weekly+=s.weekly;}
  entries.push(request);changes.push({guild:g.guild,username:name,before:clone(before),after:clone(after),poolDebit:clone(debit),sourceAvailable:selected.reduce((s,v)=>s+n(v.value.available),0),reason:why});
  saved.characters=saved.characters||{};const row=existing||{username:name,steamId:id,sources:{},requests:{},revision:0};
  row.sources=row.sources||{};row.requests=row.requests||{};
  for(const s of sources(g,name,id,saved,row))if(selected.some(v=>v.signature===s.signature))row.sources[s.key]={signature:s.signature,mode:'planned'};
  row.requests[token]={planned:true};row.revision=n(row.revision)+1;row.value=after;saved.characters[key]=row;
  saved.value=normalized(pool,week);saved.value.total-=debit.total;saved.value.available-=debit.available;saved.value.weekly-=debit.weekly;
  if(debit.total||debit.available||debit.weekly)saved.poolRevision=n(saved.poolRevision)+1;
  return true;
 }
 for(const g of [...data.guilds.values()].sort((a,b)=>a.guild.localeCompare(b.guild))){
  if(!g.guildId){review.push({guild:g.guild,reason:'缺少稳定公会标识，保留原记录'});continue;}
  for(const [id,names]of [...groups.entries()].sort((a,b)=>a[0].localeCompare(b[0]))){
   const ledger='contribution_'+g.guildId+'_'+id;
   const original=own(g.ledgers,ledger),mirror=own(g.contributions,id);
   if(!original&&!mirror&&!names.some(name=>positive(own(g.contributions,name))||positive(own(g.contributions,legacy(name)))))continue;
   const saved=clone(original||{});saved.value=saved.value||clone(mirror||{});
   if(saved.broken){review.push({guild:g.guild,reason:'账本锁定，保留原记录'});continue;}
   const divergent=saved.migrationMirror||(!saved.characterSchema&&positive(mirror)&&sig(mirror)!==sig(saved.value));
   if(divergent)notices.push({guild:g.guild,reason:'只转移服务端当前双槽账本的余额；旧镜像留存，不与余额相加'});
   const candidates=names.filter(name=>own(saved.characters,roleKey(name))||(g.members||[]).includes(name)||own(g.donations,name)!=null||sources(g,name,id,saved).length);
   // Only an explicitly reviewed plan can allocate a sole recorded contributor.
   // This is never automatic first-login migration and never changes bindings.
   for(const name of candidates){
    if(divergent)continue;
    const row=own(saved.characters,roleKey(name));
    if(Object.keys(row?.requests||{}).some(k=>k.startsWith('pool_'+g.guildId+'_'+id+'_')))continue;
    const available=sources(g,name,id,saved,row).filter(s=>!s.pooled&&!s.applied);
    const unique=[...new Map(available.map(s=>[s.signature,s])).values()];
    if(unique.length!==1)continue;
    const source=unique[0];let pool=saved.value;
    // Keep original provenance after a pool has been transferred. A later zero
    // pool must not turn an overlapping old snapshot into new free money.
    const separatedOldPart=n(saved.poolRevision)>0&&Object.keys(saved.contributionRecovery?.sources||{}).length>0
     &&n(pool.total)===n(pool.weekly)&&[10,20].includes(n(pool.total));
    for(const snapshot of separatedOldPart?[]:data.history){
     const old=snapshot.guilds.get(g.guild),prior=old&&(own(old.ledgers,ledger)?.value||own(old.contributions,id));
     if(positive(prior)){pool=prior;break;}
    }
    const newOnly=n(pool.total)===n(pool.weekly)&&[10,20].includes(n(pool.total))&&pool.donationDay!=null;
    const independent=!positive(pool)||(newOnly&&(n(source.value.total)>n(pool.total)||Number(source.value.week)<Number(pool.week)));
    if(independent&&stable(g,source))apply(g,id,saved,name,[source],{total:0,available:0,weekly:0},'history_'+g.guildId+'_'+id,
     'Reviewed stable independent per-character source in multiple diagnostics; not previously pooled or imported. Restore this role only, without guild reputation or activity rewards.');
   }
   if(positive(saved.value)){
    const pool=saved.value,manual=own(overrides,g.guildId+'|'+id);let name,why,partial=false;
    if(manual){if(!candidates.includes(manual))throw Error('人工选择的角色不属于该 SteamID 的已知角色');name=manual;why='Operator explicitly reviewed and selected this recorded character as owner of the remaining shared pool. Transfer existing funds once, never clone.';}
    else if(candidates.length===1){name=candidates[0];why='Reviewed complete diagnostics: exactly one recorded character in this guild across role rows, native roster, contribution sources and donation history. Transfer existing pool, preserving all spending.';}
    else if([10,20].includes(n(pool.total))&&n(pool.weekly)===n(pool.total)&&pool.donationDay!=null){
     const donors=candidates.filter(v=>own(g.donations,v)===pool.donationDay);
     const receipt=own(g.donationReceipts,id);
     if(donors.length===1&&receipt?.day===pool.donationDay&&(n(pool.total)===10||n(pool.available)===n(pool.total))){
      name=donors[0];partial=n(pool.total)>10;why='Reviewed completed donation receipt and unique character donation date: transfer only this day donation from the unassigned pool; retain any older ambiguous remainder.';
     }
    }
    if(name){
     const token=partial||candidates.length>1&&!manual?'donation_'+g.guildId+'_'+id+'_'+pool.donationDay:'pool_'+g.guildId+'_'+id+'_'+n(saved.poolRevision);
     const debit={total:partial?10:n(pool.total),available:partial?10:n(pool.available),weekly:partial?10:normalized(pool,week).weekly};
     apply(g,id,saved,name,[],debit,token,why);
    }
    if(positive(saved.value))review.push({guild:g.guild,guildId:g.guildId,steamId:id,candidates,remaining:clone(saved.value),reason:'剩余共享账尚不能唯一归属；保留，不清零、不重复发放'});
   }
  }
 }
 return {schemaVersion:1,approved:false,entries,changes,review,notices,serverTime:data.index.serverTime,week};
}
const api={build,load,signature:sig,legacyKey:legacy};
if(typeof module!=='undefined'&&module.exports)module.exports=api;else root.CharacterContributionRecovery=api;
})(typeof globalThis==='undefined'?this:globalThis);
