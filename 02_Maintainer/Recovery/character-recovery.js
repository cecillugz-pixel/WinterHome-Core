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
   for(const section of ['contributions','ledgers','characterKeys','donationReceipts','characterDonationReceipts'])for(const [key,v]of Object.entries(part[section]||{})){
    g[section]=g[section]||{};const prior=own(g[section],key);
    if(prior&&JSON.stringify(prior)!==JSON.stringify(v))throw Error('同一次导出出现冲突记录：'+part.guild);
    Object.defineProperty(g[section],key,{value:clone(v),enumerable:true,writable:true,configurable:true});
   }
  }
  return result;
 }
 const history=indexes.map(x=>({at:x.value.serverTime,identities:x.value.identities||{},guilds:guilds(x.value)}));
 return {index:newest.value,guilds:history[history.length-1].guilds,history};
}
function build(files,overrides={}){
 const native=load(files);
 if(native.index.recoveryVersion>=3||!Object.keys(native.index.identities||{}).length||[...native.guilds.values()].some(g=>Object.values(g.characterIndex?.users||{}).some(r=>r.key==='contribution_roles_'+g.guildId)))return buildNative(native,overrides);
 const data=native,week=Math.floor((Math.floor((data.index.serverTime+28800)/86400)-4)/7);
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
  id=own(identities,name);if(typeof id!=='string'||!/^\d{17}$/.test(id))throw Error('角色缺少有效的服务器身份映射');
  const key=roleKey(name),existing=own(saved.characters,key);
  if(existing&&(existing.username!==name))throw Error('角色所有权冲突');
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
  const storageGroups=new Map();
  for(const [auth,names]of [...groups.entries()].sort((a,b)=>a[0].localeCompare(b[0])))for(const name of names){
   const ref=own(g.characterIndex?.users,name),ledger=ref?.key||'contribution_'+g.guildId+'_'+auth;
   if(!storageGroups.has(ledger))storageGroups.set(ledger,{ledger,id:ref?(ref.legacyId||'roles'):auth,sourceId:ref?ref.legacyId:auth,names:[]});
   storageGroups.get(ledger).names.push(name);
  }
  for(const {id,names,ledger,sourceId}of storageGroups.values()){
   const original=own(g.ledgers,ledger),mirror=sourceId?own(g.contributions,sourceId):undefined;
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
     const old=snapshot.guilds.get(g.guild),prior=old&&(own(old.ledgers,ledger)?.value||(sourceId?own(old.contributions,sourceId):undefined));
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
     const receipt=sourceId?own(g.donationReceipts,sourceId):undefined;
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
// Native-role recovery uses explicit storage references. Historical identity
// maps may help list old names, but never authenticate or select an account.
function buildNative(data,overrides={}){
 const week=Math.floor((Math.floor((data.index.serverTime+28800)/86400)-4)/7);
 const entries=[],changes=[],review=[],notices=[],pools=[],historicalSources=[];
 for(const original of [...data.guilds.values()].sort((a,b)=>a.guild.localeCompare(b.guild))){
  const g=clone(original);if(!g.guildId){review.push({guild:g.guild,reason:'缺少公会标识，保留原记录'});continue;}
  const prefix='contribution_'+g.guildId+'_',roleLedger='contribution_roles_'+g.guildId;
  const names=new Set([...(g.members||[]),...Object.keys(g.characterIndex?.users||{}),...Object.keys(g.donations||{})]);
  for(const [key,value]of Object.entries(g.contributions||{}))if(!/^(?:\d{17}|legacy_[0-9a-f]+|test_[0-9a-f]+|local_\d+)$/.test(key)&&value&&typeof value==='object')names.add(key);
  for(const ledger of Object.values(g.ledgers||{}))for(const role of Object.values(ledger?.characters||{}))if(typeof role.username==='string')names.add(role.username);
  const candidates=[...names].sort();
  const tokenPart=name=>{let h=14695981039346656037n;for(const b of new TextEncoder().encode(name))h=BigInt.asUintN(64,(h^BigInt(b))*1099511628211n);return h.toString(16);};
  const rk=name=>g.characterKeys?.[name]||[...new TextEncoder().encode(name)].map(b=>b.toString(16).padStart(2,'0')).join('');
  function target(name){
   const ref=own(g.characterIndex?.users,name);if(ref)return ref.key;
   const matches=Object.entries(g.ledgers||{}).filter(([key,l])=>key.startsWith(prefix)&&own(g.contributions,key.slice(prefix.length))&&own(l.characters,rk(name))?.username===name);
   if(matches.length>1)return roleLedger;
   return matches[0]?.[0]||roleLedger;
  }
  const ledgers=g.ledgers||(g.ledgers={});
  const get=key=>ledgers[key]||(ledgers[key]={});
  function applyPreview(request,resume=false){
   const source=get(request.sourceKey),dest=get(request.targetKey),key=rk(request.username);
   dest.characters=dest.characters||{};
   const row=dest.characters[key]||(dest.characters[key]={username:request.username,value:{},revision:0});
   if(row.username!==request.username)throw Error('角色账户所有者冲突');
   const before=normalized(row.value,week),after=clone(before),receipt=own(row.transfers,request.sourceKey+':'+request.token);
   if(!receipt){for(const k of ['total','available','weekly'])after[k]+=k==='weekly'&&resume&&source.characterTransfers[request.token].week!==week?0:request.pool[k];for(const k of ['total','available','weekly'])n(after[k]);row.revision=n(row.revision)+1;row.value=after;}
   if(request.sourceRole){row.sources={...(source.characters[request.sourceRole]?.sources||{}),...(row.sources||{})};}
   if(!resume){const origin=request.sourceRole?source.characters[request.sourceRole]:source;origin.value=normalized(origin.value,week);for(const k of ['total','available','weekly'])origin.value[k]-=request.pool[k];if(request.sourceRole)origin.revision=n(origin.revision)+1;else source.poolRevision=n(source.poolRevision)+1;}
   entries.push(request);changes.push({guild:g.guild,username:request.username,before,after,poolDebit:resume?{total:0,available:0,weekly:0}:clone(request.pool),sourceAvailable:0,reason:request.reason});
  }
  // Re-exported pending journals can be resumed by the same manual action.
  for(const [sourceKey,source]of Object.entries(ledgers))for(const tx of Object.values(source.characterTransfers||{})){
   if(tx.status==='done')continue;
   if(!tx.request||tx.request.sourceKey!==sourceKey)throw Error('旧账转移记录不完整，停止生成');
   if(target(tx.request.username)!==tx.request.targetKey)throw Error('待完成恢复的角色索引已改变');
   applyPreview(clone(tx.request),true);
  }
  function transfer(sourceKey,name,pool,sourceRole){
   const source=get(sourceKey),origin=sourceRole?source.characters[sourceRole]:source;
   const targetKey=target(name),dest=get(targetKey),row=own(dest.characters,rk(name));
   const revision=n(sourceRole?origin.revision:origin.poolRevision);
   const request={accountVersion:2,mode:'transfer_character',guild:g.guild,guildId:g.guildId,username:name,sourceKey,targetKey,
    expectedPoolRevision:revision,expectedRoleRevision:n(row?.revision),expectedRole:sig(normalized(row?.value,week)),expectedPool:sig(origin.value),pool,
    token:'auto_'+(sourceRole?'role_':'pool_')+revision+'_'+tokenPart(name),reason:'Automatically matched historical account ownership by native character name and recorded source receipts; accumulate distinct funds once without changing reputation.'};
   if(sourceRole){request.sourceRole=sourceRole;request.mode='transfer_character_role';}
   applyPreview(request);
  }
  // Only the newest snapshot of each distinct storage account is present in
  // g.ledgers. Old export times are evidence, never additional money to sum.
  for(const [sourceKey,source]of Object.entries(ledgers)){
   if(!sourceKey.startsWith(prefix)||!/^(?:\d{17}|test_[0-9a-f]+|local_\d+)$/.test(sourceKey.slice(prefix.length)))continue;
   for(const [sourceRole,role]of Object.entries(source.characters||{})){
    const name=role.username;if(!name||sourceRole!==rk(name)||sourceKey===target(name)||!positive(role.value))continue;
    const dest=own(get(target(name)).characters,rk(name));
    const common=Object.keys(role.sources||{}).some(k=>own(dest?.sources,k))||Object.keys(role.transfers||{}).some(k=>own(dest?.transfers,k))||Object.keys(role.requests||{}).some(k=>own(dest?.requests,k));
    if(common||positive(dest?.value)&&sig(role.value)===sig(dest.value)){
     review.push({guild:g.guild,username:name,sourceKey,reason:'同名历史角色账与当前账存在重叠凭据或相同快照，自动保留，不重复累加'});continue;
    }
    const value=normalized(role.value,week);transfer(sourceKey,name,{total:value.total,available:value.available,weekly:value.weekly},sourceRole);
   }
  }
  const sources=new Map();
  for(const [key,ledger]of Object.entries(ledgers))if(key.startsWith(prefix)&&/^(?:\d{17}|test_[0-9a-f]+|local_\d+)$/.test(key.slice(prefix.length)))sources.set(key,ledger);
  for(const [id,value]of Object.entries(g.contributions||{}))if(/^(?:\d{17}|test_[0-9a-f]+|local_\d+)$/.test(id)&&!candidates.includes(id)&&!sources.has(prefix+id))sources.set(prefix+id,get(prefix+id));
  for(const [sourceKey,source]of sources){
   const id=sourceKey.slice(prefix.length);
   if(source.broken){review.push({guild:g.guild,sourceKey,reason:'旧账锁定，保留原记录'});continue;}
   source.value=source.value||clone(own(g.contributions,id)||{});
   if(!positive(source.value))continue;
   if(source.migrationMirror)notices.push({guild:g.guild,reason:'旧账 '+sourceKey+' 使用当前账本余额；旧镜像保留且不重复相加'});
   const remaining=normalized(source.value,week);
   pools.push({guild:g.guild,sourceKey,candidates,remaining:clone(remaining)});
   const manual=own(overrides,sourceKey);
   let selections=manual;
   if(selections===undefined){
    const owners=new Set();
    for(const role of Object.values(source.characters||{}))if(candidates.includes(role.username))owners.add(role.username);
    for(const [name,ref]of Object.entries(g.characterIndex?.users||{}))if(ref.key===sourceKey||ref.legacyId===id)owners.add(name);
    for(const snapshot of data.history)for(const [name,oldId]of Object.entries(snapshot.identities||{}))if(oldId===id&&candidates.includes(name))owners.add(name);
    if(source.username&&candidates.includes(source.username))owners.add(source.username);
    for(const name of candidates)if(['username:'+name,'legacy:legacy_'+rk(name),'legacy-ledger:legacy_'+rk(name)].some(k=>own(source.contributionRecovery?.sources,k)))owners.add(name);
    if(!owners.size&&candidates.length===1)owners.add(candidates[0]);
    if(owners.size===1){const username=[...owners][0];selections=[{username,total:remaining.total,available:remaining.available,weekly:remaining.weekly}];}
    else {
     // A recorded source signature identifies exactly what entered the shared
     // pool. Split automatically only if those per-role portions conserve it.
     const shares=[];
     for(const name of owners){
      const keys=['username:'+name,'legacy:legacy_'+rk(name),'legacy-ledger:legacy_'+rk(name)];
      const receipts=keys.map(k=>own(source.contributionRecovery?.sources,k)).filter(Boolean);
      const signatures=[...new Set(receipts.map(r=>r.signature))];
      if(signatures.length!==1)continue;
      const parts=signatures[0].split(':');
      shares.push({username:name,total:n(Number(parts[0])),available:n(Number(parts[1])),weekly:Number(parts[3])===week?n(Number(parts[2])):0});
     }
     if(shares.length&&['total','available','weekly'].every(k=>shares.reduce((v,r)=>v+r[k],0)===remaining[k]))selections=shares;
     else if([10,20].includes(remaining.total)&&remaining.weekly===remaining.total&&source.value.donationDay!=null){
      const receipt=own(g.donationReceipts,id),day=source.value.donationDay;
      const donors=[...owners].filter(name=>own(g.donations,name)===day);
      if(donors.length===1&&receipt?.day===day&&(remaining.total===10||remaining.available===remaining.total))selections=[{username:donors[0],total:10,available:remaining.total===10?remaining.available:10,weekly:10}];
     }
    }
   }
   if(selections!==undefined&&!Array.isArray(selections))throw Error('人工分配必须逐角色填写');
   const used=new Set();
   for(const allocation of selections||[]){
    if(!candidates.includes(allocation.username)||used.has(allocation.username))throw Error('角色不在公会历史候选中，或重复分配');used.add(allocation.username);
    const pool={total:n(allocation.total),available:n(allocation.available),weekly:n(allocation.weekly)};
    if(!pool.total&&!pool.available&&!pool.weekly)continue;
    if(pool.available>pool.total||pool.weekly>pool.total)throw Error('可用或本周贡献不能大于累计贡献');
    const current=normalized(source.value,week);for(const k of ['total','available','weekly'])if(pool[k]>current[k])throw Error('人工分配超过旧账户剩余'+k);
    const targetKey=target(allocation.username),dest=get(targetKey),row=own(dest.characters,rk(allocation.username));
    const request={accountVersion:2,mode:'transfer_character',guild:g.guild,guildId:g.guildId,username:allocation.username,sourceKey,targetKey,
     expectedPoolRevision:n(source.poolRevision),expectedRoleRevision:n(row?.revision),expectedRole:sig(normalized(row?.value,week)),expectedPool:sig(source.value),pool,
     token:'split_'+n(source.poolRevision)+'_'+tokenPart(allocation.username),reason:'Administrator reviewed historical guild pool ownership and exact character amounts; transfer existing funds without changing reputation or activity.'};
    if(request.token.length>120)throw Error('角色名过长，无法生成恢复凭据');
    applyPreview(request);
   }
   if(positive(source.value))review.push({guild:g.guild,guildId:g.guildId,sourceKey,candidates,remaining:clone(source.value),reason:'旧共享账户剩余资金缺少可唯一归属的角色记录，系统已保留；没有自动平均分配或复制'});
  }
  // Old per-role snapshots are not shared pools. Require a separate explicit
  // ownership/independence confirmation and use the original guarded source API.
  for(const name of candidates){
   const key=target(name),dest=get(key),row=own(dest.characters,rk(name)),oldKey='legacy_'+rk(name);
   const all=[];
   for(const [sourceKey,value]of [['username:'+name,own(g.contributions,name)],['legacy:'+oldKey,own(g.contributions,oldKey)],['legacy-ledger:'+oldKey,own(ledgers,prefix+oldKey)?.value]]){
    if(!positive(value))continue;
    const signature=sig(value);
    const applied=Object.values(ledgers).some(l=>Object.values(l.characters||{}).some(r=>r.username===name&&(own(r.sources,sourceKey)||Object.values(r.sources||{}).some(s=>s.signature===signature))));
    const pooled=Object.values(ledgers).some(l=>Object.values(l.contributionRecovery?.sources||{}).some(r=>r.signature===signature));
    if(!applied&&!pooled&&!all.some(s=>s.signature===signature))all.push({key:sourceKey,value:clone(value),signature});
   }
   const choiceKey='history|'+key+'|'+name;
   for(const source of all)historicalSources.push({guild:g.guild,username:name,targetKey:key,choiceKey,...source});
   let chosen=own(overrides,choiceKey);
   if(chosen===undefined){
    chosen=[];
    const current=normalized(row?.value,week);
    const fresh=!positive(current)||(current.total===current.weekly&&current.donationDay!=null);
    const unrelatedPools=[...sources.values()].every(l=>!positive(l.value)||(n(l.value.total)===n(l.value.weekly)&&[10,20].includes(n(l.value.total))&&l.value.donationDay!=null));
    if(all.length===1&&fresh&&unrelatedPools)chosen=[all[0].key];
    else if(all.length)review.push({guild:g.guild,username:name,reason:'同名旧快照可能与现有角色或共享余额重叠，系统已保留来源，未盲目相加'});
   }
   if(!Array.isArray(chosen))throw Error('旧角色来源选择无效');
   for(const selected of chosen){
    const source=all.find(s=>s.key===selected);if(!source)throw Error('所选旧角色来源已经变化或恢复过');
    const current=own(dest.characters,rk(name)),before=normalized(current?.value,week),after=clone(before);
    const amount=normalized(source.value,week);
    for(const k of ['total','available','weekly'])after[k]=n(after[k]+amount[k]);
    const request={guild:g.guild,guildId:g.guildId,username:name,accountVersion:2,mode:'allocate_character',
     expectedRoleRevision:n(current?.revision),expectedPoolRevision:n(dest.poolRevision),expectedRole:sig(before),expectedPool:sig(dest.value||{}),
     pool:{total:0,available:0,weekly:0},sources:[{key:source.key,signature:source.signature,weekly:amount.weekly}],
     token:'history_'+tokenPart(name)+'_'+n(current?.revision),reason:'Automatically matched native character history, excluded applied aliases and overlapping shared funds, and accumulated the independent old role source once.'};
    if(request.token.length>120)throw Error('角色名过长，无法生成恢复凭据');
    entries.push(request);changes.push({guild:g.guild,username:name,before,after,poolDebit:{total:0,available:0,weekly:0},sourceAvailable:amount.available,reason:request.reason});
    dest.characters=dest.characters||{};dest.characters[rk(name)]={...(current||{}),username:name,value:after,revision:n(current?.revision)+1,sources:{...(current?.sources||{}),[source.key]:{signature:source.signature}}};
   }
  }
 }
 const grouped=new Map();
 for(const change of changes){
  const key=change.guild+'\n'+change.username;
  if(!grouped.has(key))grouped.set(key,{...clone(change),operations:0,poolDebit:{total:0,available:0,weekly:0},sourceAvailable:0});
  const row=grouped.get(key);row.after=clone(change.after);row.operations++;
  for(const k of ['total','available','weekly'])row.poolDebit[k]+=change.poolDebit[k];row.sourceAvailable+=change.sourceAvailable;
 }
 return {schemaVersion:1,recoveryVersion:4,approved:false,entries,changes,accounts:[...grouped.values()],review,notices,pools,historicalSources,serverTime:data.index.serverTime,week};
}

const api={build,load,signature:sig,legacyKey:legacy};
if(typeof module!=='undefined'&&module.exports)module.exports=api;else root.CharacterContributionRecovery=api;
})(typeof globalThis==='undefined'?this:globalThis);
