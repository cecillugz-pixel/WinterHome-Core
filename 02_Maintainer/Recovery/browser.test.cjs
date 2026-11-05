'use strict';
const fs=require('node:fs'),path=require('node:path');
const assert=require('node:assert/strict'),{chromium}=require('playwright'),{fixture}=require('./character-recovery.test.cjs');
(async()=>{
 const dir=path.resolve('work/recovery-browser-fixture');fs.mkdirSync(dir,{recursive:true});
 for(const [name,value]of Object.entries(fixture().files))fs.writeFileSync(path.join(dir,name),JSON.stringify(value));
 const browser=await chromium.launch({executablePath:'/usr/bin/chromium',headless:true,args:['--no-sandbox']});
 try{
  const page=await browser.newPage();const network=[];page.on('request',r=>{if(/^https?:/.test(r.url()))network.push(r.url());});
  const html=fs.readFileSync(path.join(__dirname,'恢复贡献.html'),'utf8').replace('<script src="character-recovery.js"></script>','<script>'+fs.readFileSync(path.join(__dirname,'character-recovery.js'),'utf8')+'</script>');
  await page.setContent(html);
  await page.locator('#folder').setInputFiles(dir);await page.locator('#result').waitFor({state:'visible'});
  assert.equal(await page.locator('#error').textContent(),'');assert.equal(await page.locator('#rows tr').count(),1);
  assert.match(await page.locator('#rows').textContent(),/170 \/ 170/);assert.equal(await page.locator('#save').isEnabled(),true);
  assert.equal(await page.locator('input[type=number],input[type=checkbox]').count(),0);
  const [download]=await Promise.all([page.waitForEvent('download'),page.locator('#save').click()]);
  assert.equal(download.suggestedFilename(),'approved-contribution-merges.json');
  const out=path.resolve('work/recovery-browser-download.json');await download.saveAs(out);
  const plan=JSON.parse(fs.readFileSync(out));assert.equal(plan.approved,true);assert.equal(plan.entries.length,1);assert.equal(plan.entries[0].username,'role');assert.equal(plan.entries[0].pool.available,170);
  const native=require('./native-recovery.test.cjs'),automatic=require('./automatic-recovery.test.cjs');
  for(const [name,value]of Object.entries(automatic.automaticFixture()))fs.writeFileSync(path.join(dir,name),JSON.stringify(value));
  await page.locator('#folder').setInputFiles(dir);await page.locator('#result').waitFor({state:'visible'});
  assert.equal(await page.locator('#rows tr').count(),2);assert.match(await page.locator('#rows').textContent(),/150 \/ 107/);
  assert(await page.locator('#save').isEnabled());assert.equal(await page.locator('input[type=number],input[type=checkbox]').count(),0);
  const [nativeDownload]=await Promise.all([page.waitForEvent('download'),page.locator('#save').click()]);
  await nativeDownload.saveAs(path.resolve('work/native-browser-download.json'));
  const nativePlan=JSON.parse(fs.readFileSync('work/native-browser-download.json'));
  assert.equal(nativePlan.entries.length,2);assert(nativePlan.entries.every(e=>e.mode==='transfer_character'&&!e.steamId));
  for(const [name,value]of Object.entries(native.fixture()))fs.writeFileSync(path.join(dir,name),JSON.stringify(value));
  await page.locator('#folder').setInputFiles(dir);await page.waitForFunction(()=>document.querySelector('#rows').children.length===0&&document.querySelector('#save').disabled);assert.equal(await page.locator('#rows tr').count(),0);assert(await page.locator('#save').isDisabled());assert.match(await page.locator('#review').textContent(),/150/);
  console.log('PASS Chromium automatic role merge: recorded per-role amounts detected and accumulated, no manual amounts/checkboxes, one-click executable file download; unowned funds retained');
  assert.equal(network.length,0);console.log('PASS real Chromium rendered HTML: folder load, exact170 preview, automatic matching, native file download, no HTTP traffic');
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
