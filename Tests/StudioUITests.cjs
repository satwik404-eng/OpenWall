// Exercise the shipped Windows UI with the same JSON/message contract as WebView2.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require(process.env.OPENWALL_PLAYWRIGHT || 'playwright');
const root = path.resolve(__dirname, '..');
const catalog = JSON.parse(fs.readFileSync(path.join(root, 'Shared/motion-catalog.json'), 'utf8'));
const fixture = {
  state: { videos: [], playlist: [], assignments: { main: 'aurora' }, playback: {}, manualPause: false, pauseOnBattery: true, pauseInFullScreen: true, speed: 1, motionFPS: 60, videoQuality: {}, shuffleEnabled: false },
  wallpapers: catalog.items.map(item => ({id:item.id,name:item.name,filename:null})),
  target: 'all', status: 'Wallpaper is live', paused: false, importing: false,
  version: '2.0.1', suggestedFolder: 'C:\\Pictures\\OpenWall', sentAt: Date.now(), displays: [{ id: 'main', name: 'Display 1 · Main' }],
  update: {status:'You’re up to date. OpenWall 2.0.1.',busy:false,progress:0,available:false,readyToInstall:false,buttonTitle:'Up to date'}
};
(async () => {
  const browser = await chromium.launch({headless:true,...(process.env.OPENWALL_CHROME?{executablePath:process.env.OPENWALL_CHROME}:{})});
  const page = await browser.newPage({viewport:{width:1180,height:850},deviceScaleFactor:1});
  const errors=[]; page.on('pageerror',error=>errors.push(error.message));
  await page.route('**/*',async route=>{
    const url=new URL(route.request().url());
    if(url.host!=='app.openwall.local'){await route.abort();return;}
    const name=path.basename(url.pathname)||'index.html';
    const file=path.join(root,name==='motion-catalog.js'?'Shared':'Windows/Assets',name);
    const type=name.endsWith('.js')?'text/javascript':name.endsWith('.css')?'text/css':'text/html';
    if(!fs.existsSync(file)){await route.fulfill({status:404,body:'Not found'});return;}
    await route.fulfill({status:200,contentType:type,body:fs.readFileSync(file)});
  });
  await page.addInitScript(()=>{
    window.__commands=[]; window.__listeners=[];
    window.chrome={webview:{postMessage:message=>window.__commands.push(message),addEventListener:(type,listener)=>window.__listeners.push(listener)}};
    window.__emit=value=>window.__listeners.forEach(listener=>listener({data:value}));
  });
  await page.goto('https://app.openwall.local/index.html');
  const emit=async extra=>page.evaluate(value=>window.__emit(value),{...structuredClone(fixture),...extra});
  await emit();
  const setup = page.getByRole('dialog', { name:'Choose your wallpaper folder' });
  assert.equal(await setup.isVisible(), true);
  await setup.getByRole('button', { name:'Choose Another Folder…' }).click();
  assert.equal(await page.evaluate(()=>window.__commands.at(-1).command), 'chooseFolder');
  await setup.getByRole('button', { name:'Use Default Folder' }).click();
  assert.equal(await page.evaluate(()=>window.__commands.at(-1).command), 'defaultFolder');
  fixture.state.mediaFolder = fixture.suggestedFolder;
  await emit();
  assert.equal(await setup.isHidden(), true);
  assert.equal(await page.locator('.feature').count(),12);
  assert.equal(await page.locator('.queue-row').count(),5);
  assert.equal(await page.locator('.collection').count(),4);
  for(const [label,command] of [['Next wallpaper','next'],['Previous wallpaper','previous'],['Shuffle wallpapers','shuffle']]){
    await page.getByRole('button',{name:label,exact:true}).click();
    assert.equal(await page.evaluate(()=>window.__commands.at(-1).command),command);
  }
  await page.locator('#search').fill('Northern');
  assert.equal(await page.locator('.card').count(),1);
  await page.locator('#search').fill('');
  const photo = { id:'mountain', name:'Mountain photo', filename:'mountain.jpg', photo:true };
  fixture.wallpapers.push(photo);
  await emit();
  await page.getByRole('navigation').getByRole('button', { name:'My media' }).click();
  assert.equal(await page.locator('.card').count(), 1);
  await page.getByRole('button', { name:'Apply Mountain photo' }).click();
  assert.deepEqual(await page.evaluate(()=>window.__commands.at(-1)), {command:'apply',id:'mountain'});
  await emit({state:{...fixture.state,assignments:{main:'mountain'}}});
  assert.equal(await page.locator('.quality-control').count(), 0);
  await page.getByRole('navigation').getByRole('button', { name:'Discover' }).click();
  const output=process.env.OPENWALL_UI_OUTPUT||path.join(root,'.logs/studio-windows.png');
  fs.mkdirSync(path.dirname(output),{recursive:true});
  await page.screenshot({path:output,fullPage:true});
  const available={...fixture.update,status:'OpenWall 2.0.2 is available. Would you like to download it?',available:true,availableVersion:'2.0.2',buttonTitle:'Update Available'};
  await emit({update:available});
  assert.equal(await page.locator('#updatePrompt').isVisible(),true);
  assert.equal(await page.locator('#updateButton').isEnabled(),true);
  await page.locator('#updateButton').click();
  assert.equal(await page.evaluate(()=>window.__commands.at(-1).command),'downloadUpdate');
  await emit({update:{...available,busy:true,progress:.5,buttonTitle:'Downloading…'}});
  assert.equal(await page.locator('#updateButton').isDisabled(),true);
  await emit({update:{...available,available:false,readyToInstall:true,buttonTitle:'Downloaded'}});
  assert.equal(await page.locator('#updateButton').isDisabled(),true);
  assert.equal(await page.locator('#updateButton').textContent(),'Downloaded');
  assert.equal(await page.locator('#restartUpdate').isVisible(),true);
  await page.locator('#restartUpdate').click();
  assert.equal(await page.evaluate(()=>window.__commands.at(-1).command),'installUpdate');
  await page.locator('#nav button[data-page="Settings"]').click();
  assert.match(await page.locator('.settings').innerText(),/5 hours/);
  assert.equal(await page.locator('.folder-path').textContent(),fixture.suggestedFolder);
  await page.getByRole('button', { name:'Check for New Media' }).click();
  assert.equal(await page.evaluate(()=>window.__commands.at(-1).command),'refreshFolder');
  assert.match(await page.locator('.settings').innerText(),/Restart and install/);
  assert.equal(await page.locator('#notice').isHidden(),true);
  await page.setViewportSize({width:940,height:720});
  const overflow=await page.evaluate(()=>({horizontal:document.documentElement.scrollWidth>innerWidth,player:document.querySelector('.player').getBoundingClientRect().right>innerWidth}));
  assert.deepEqual(overflow,{horizontal:false,player:false});
  assert.deepEqual(errors,[]);
  console.log('PASS: folder setup, photo controls, studio UI, wallpaper navigation/shuffle dispatch, search, update prompt/download/disabled/restart states, settings, minimum-width layout and no JS errors');
  await browser.close();
})().catch(error=>{console.error(error);process.exit(1);});
