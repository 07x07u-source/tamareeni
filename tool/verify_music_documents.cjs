const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('node:assert/strict');
for (const file of fs.readdirSync(process.argv[2]).filter(f => f.endsWith('.html'))) {
  const html = fs.readFileSync(path.join(process.argv[2], file), 'utf8');
  const messages = [], calls = [];
  const context = {document:{getElementById:id=>({id})},TamareeniMusic:{postMessage:m=>messages.push(JSON.parse(m))}};
  context.window = context;
  vm.createContext(context);
  for (const match of html.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/g)) vm.runInContext(match[1], context, {timeout:1000});
  if (file.startsWith('spotify')) {
    const listeners={};
    context.onSpotifyIframeApiReady({createController:(el,opts,ready)=>{
      assert.match(opts.uri,/^spotify:(track|playlist):[A-Za-z0-9]{22}$/);
      assert.equal(opts.height,80);
      ready({pause:()=>calls.push('pause'),addListener:(event,callback)=>listeners[event]=callback});
    }});
    listeners.ready(); listeners.playback_update({data:{isPaused:false}});
    context.pauseMusic(); assert.deepEqual(calls,['pause']);
  } else {
    let options;
    context.YT={Player:function(el,opts){options=opts;this.pauseVideo=()=>calls.push('pause');return this;}};
    context.onYouTubeIframeAPIReady();
    assert.equal(options.playerVars.autoplay,0);
    assert.equal(options.playerVars.controls,1);
    assert.equal(options.playerVars.origin,'https://com.yaser.tamareeni');
    if(file.includes('playlist')) assert.equal(options.playerVars.listType,'playlist');
    else assert.match(options.videoId,/^[A-Za-z0-9_-]{11}$/);
    options.events.onReady(); options.events.onStateChange({data:1});
    context.pauseMusic(); assert.deepEqual(calls,['pause']);
    options.events.onError(); assert.equal(messages.at(-1).event,'error');
  }
  assert(messages.some(m=>m.event==='ready'));
  assert(messages.some(m=>m.event==='state'&&m.state===1));
  console.log(`PASS ${file}: JavaScript parsed and official callbacks exercised`);
}
