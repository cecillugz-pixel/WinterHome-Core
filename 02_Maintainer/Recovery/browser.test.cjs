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
  assert.match(await page.locator('#rows').textContent(),/170 \/ 170/);assert.equal(await page.locator('#save').isDisabled(),true);
  await page.locator('#approve').check();assert.equal(await page.locator('#save').isEnabled(),true);
  const [download]=await Promise.all([page.waitForEvent('download'),page.locator('#save').click()]);
  assert.equal(download.suggestedFilename(),'approved-contribution-merges.json');
  const out=path.resolve('work/recovery-browser-download.json');await download.saveAs(out);
  const plan=JSON.parse(fs.readFileSync(out));assert.equal(plan.approved,true);assert.equal(plan.entries.length,1);assert.equal(plan.entries[0].username,'role');assert.equal(plan.entries[0].pool.available,170);
  assert.equal(network.length,0);console.log('PASS real Chromium rendered HTML: folder load, exact170 preview, approval checkbox, native file download, no HTTP traffic');
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
