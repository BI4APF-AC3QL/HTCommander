String loginPage(String csrf, {bool failed = false}) =>
    '''<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>HTCommander 登录</title><style>body{font:18px system-ui;background:#101827;color:#eef4ff;margin:0;padding:8vh 24px}main{max-width:420px;margin:auto}input,button{box-sizing:border-box;width:100%;font:inherit;padding:14px;margin:12px 0;border-radius:10px}button{background:#67d4bc;border:0}small{color:#aabbd3}</style>
<main><h1>HTCommander</h1><p>连接 Windows 电台</p>
${failed ? '<p role="alert">密码错误，请重试</p>' : ''}
<form method="post" action="/login"><input type="hidden" name="csrf" value="$csrf">
<label for="password">远程访问密码</label>
<input id="password" name="password" type="password" required autocomplete="current-password" maxlength="1024">
<button>登录</button></form><small>密码在电脑的远程操控设置中配置。</small></main></html>''';

const remoteMobilePage = r'''<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<title>HTCommander 远程操控</title><style>
:root{color-scheme:dark}*{box-sizing:border-box}body{margin:0;background:#101827;color:#eef4ff;font:16px system-ui}main{max-width:680px;margin:auto;padding:24px 18px 40px}header{display:flex;align-items:center;justify-content:space-between;gap:16px}h1{font-size:24px}h2{font-size:17px;margin:0 0 14px}.card{background:#1c293d;border:1px solid #33445e;border-radius:16px;padding:18px;margin:16px 0}.muted{color:#adbed5;font-size:14px;line-height:1.6}button,select,input{font:inherit}button,select{border:1px solid #40536f;background:#253752;color:inherit;border-radius:10px;padding:12px;min-height:48px}select{width:100%;margin:8px 0 12px}button{cursor:pointer}button:disabled{opacity:.45;cursor:default}a{color:#7fe3cf}label{display:block;margin:8px 0}.row{display:flex;gap:12px;align-items:center;flex-wrap:wrap}.row>*{flex:1}input[type=range]{width:100%;min-height:40px;accent-color:#79ddc7}#ptt{width:100%;min-height:112px;font-size:23px;background:#234c48;border:2px solid #70d7bc;touch-action:none;user-select:none;-webkit-user-select:none}#ptt.active{background:#963849;border-color:#ff849d}#notice{white-space:pre-wrap;color:#ffcea0;min-height:24px}#connection{font-size:14px;color:#79ddc7}#frequency{font:28px ui-monospace,monospace;margin:8px 0}footer{display:flex;justify-content:space-between;align-items:center;gap:16px;margin-top:24px}
</style></head><body><main>
<header><h1>远程电台</h1><span id="connection" role="status">正在连接…</span></header>
<div id="notice" role="alert"></div>
<section class="card"><h2 id="radio">Windows 电台</h2><div id="frequency">— MHz</div><div id="status" class="muted">等待电脑连接电台</div>
<label for="channel">信道 A</label><select id="channel" disabled></select>
<div class="row"><button id="scan" disabled>开启扫描</button><button id="listen">开启收听</button></div>
<label for="volume">电台音量 <span id="volumeValue">0</span></label><input id="volume" type="range" min="0" max="15" step="1" disabled>
<label for="playback">手机播放音量</label><input id="playback" type="range" min="0" max="1" value="0.8" step="0.05">
</section>
<section class="card"><h2>按住讲话 / PTT</h2><p id="txHint" class="muted">电脑需启用远程发射与“允许发射”。手机麦克风需要 HTTPS。</p><button id="ptt" disabled>按住讲话</button><p class="muted">松手、切到后台或断线即停止。连续讲话上限 60 秒。</p></section>
<footer><a href="/index.html">完整界面 · 地图/APRS</a><button id="logout">退出登录</button></footer>
</main><script>
'use strict';
const $=id=>document.getElementById(id);
let socket,clientId=-1,state={},channels=[],listSignature='',retry=null,stableTimer=null,failed=0,socketGeneration=0,lastMessageAt=0,lastStateAt=0;
let audio=null,gain=null,nextAudio=0,listening=false,micStream=null,micNode=null,micSource=null,micMute=null;
let pressed=false,transmitting=false,micPosition=0,selected=-1,micGeneration=0;
function notice(text){$('notice').textContent=text||'';}
function send(op){if(socket&&socket.readyState===WebSocket.OPEN){try{socket.send(typeof op==='string'?op:'remote:'+JSON.stringify(op));return true;}catch(_){return false;}}return false;}
function stopPtt(){pressed=false;transmitting=false;micGeneration++;send({op:'pttStop'});if(micStream)micStream.getTracks().forEach(t=>t.stop());if(micNode)micNode.disconnect();if(micSource)micSource.disconnect();if(micMute)micMute.disconnect();micStream=micNode=micSource=micMute=null;$('ptt').classList.remove('active');$('ptt').textContent='按住讲话';}
function scheduleReconnect(reason='连接中断'){if(retry||document.hidden||navigator.onLine===false)return;const attempt=Math.min(failed,6);const base=Math.min(30000,1000*Math.pow(2,Math.max(0,attempt-1)));const delay=Math.round(base*(.8+Math.random()*.4));$('connection').textContent=reason+'，'+Math.ceil(delay/1000)+' 秒后重连';retry=setTimeout(()=>{retry=null;open();},delay);}
async function checkLogin(){try{const controller=new AbortController();const timer=setTimeout(()=>controller.abort(),4000);const response=await fetch('/remote.html?connection-check='+Date.now(),{credentials:'same-origin',cache:'no-store',signal:controller.signal});clearTimeout(timer);if(response.redirected||new URL(response.url).pathname==='/login'){location.replace('/login');}}catch(_) {}}
function closeDescription(code){return ({1000:'正常关闭',1001:'服务关闭或页面离开',1006:'网络或反向代理中断',4000:'长时间未收到服务数据',4001:'发送失败或页面恢复',4002:'Windows 状态响应超时'})[code]||'服务端关闭连接';}
function open(){clearTimeout(retry);retry=null;let current;const generation=++socketGeneration;$('connection').textContent='正在连接电脑…';
 try{current=new WebSocket((location.protocol==='https:'?'wss://':'ws://')+location.host+'/websocket.aspx');}catch(_){failed++;scheduleReconnect();return;}
 socket=current;current.binaryType='arraybuffer';
 current.onopen=()=>{if(generation!==socketGeneration)return;lastMessageAt=lastStateAt=Date.now();$('connection').textContent='已连接电脑';clearTimeout(stableTimer);stableTimer=setTimeout(()=>{if(generation===socketGeneration&&socket===current&&current.readyState===WebSocket.OPEN)failed=0;},30000);send({op:'state'});if(listening)send('audioon');};
 current.onmessage=event=>{if(generation!==socketGeneration)return;lastMessageAt=Date.now();if(typeof event.data!=='string'){playAudio(event.data);return;}
  if(event.data.startsWith('remote:')){const msg=JSON.parse(event.data.slice(7));if(msg.clientId!==undefined)clientId=msg.clientId;if(msg.error){notice(msg.error);stopPtt();}if(msg.state){lastStateAt=Date.now();state=msg.state;render();}}
 };
 current.onclose=event=>{if(generation!==socketGeneration)return;clearTimeout(stableTimer);stableTimer=null;socket=null;stopPtt();state={};render();failed++;const code=event?.code||0;scheduleReconnect('连接已断开：'+closeDescription(code)+'（代码 '+(code||'未知')+'）');if(failed>=3)void checkLogin();};
 current.onerror=()=>{if(generation===socketGeneration)try{current.close();}catch(_){scheduleReconnect();}};
}
function render(){
 const connected=state.connected===true;const s=state.settings||{};channels=state.channels||[];
 const sig=JSON.stringify(channels);if(sig!==listSignature){listSignature=sig;$('channel').replaceChildren(...channels.map(c=>{const o=document.createElement('option');o.value=c.channelId;o.textContent=(c.channelId+1)+' · '+(c.name||'未命名')+' · '+((c.rxFreq||0)/1e6).toFixed(5);return o;}));}
 selected=s.channelA??-1;$('channel').value=String(selected);$('channel').disabled=!connected||state.txOwner!=null;
 const c=channels.find(c=>c.channelId===selected);$('frequency').textContent=c?((c.rxFreq||0)/1e6).toFixed(5)+' MHz':'— MHz';
 $('status').textContent=!connected?'请先在 Windows 连接电台':(state.audio?'音频通道已连接':'电脑尚未启用电台音频')+(s.scan?' · 扫描中':'');
 $('scan').textContent=s.scan?'停止扫描':'开启扫描';$('scan').disabled=!connected||state.txOwner!=null;
 $('volume').disabled=!connected||state.txOwner!=null;if(document.activeElement!==$('volume'))$('volume').value=state.volume||0;$('volumeValue').textContent=state.volume||0;
 const own=state.txOwner===clientId;const ready=connected&&state.audio&&state.txAllowed&&window.isSecureContext;
 $('ptt').disabled=!ready||(state.txOwner!=null&&!own);
 $('txHint').textContent=!window.isSecureContext?'手机麦克风需要 HTTPS 地址；当前可控制与收听。':!state.txAllowed?'请在电脑启用远程发射和“允许发射”。':!state.audio?'请在电脑启用电台音频。':(state.txOwner!=null&&!own)?'其他客户端正在讲话。':'按住按钮讲话，松手停止。';
 if(pressed&&own){transmitting=true;$('ptt').classList.add('active');$('ptt').textContent='正在发射 · 松手停止';}else if(transmitting&&!own){stopPtt();notice('发射已停止。');}
}
async function context(){if(!audio){audio=new (window.AudioContext||window.webkitAudioContext)({sampleRate:32000});gain=audio.createGain();gain.gain.value=Number($('playback').value);gain.connect(audio.destination);}await audio.resume();return audio;}
function playAudio(data){if(!listening||!audio||audio.state!=='running')return;const v=new DataView(data);if(v.byteLength<6||v.getUint8(0)!==241)return;const n=v.getUint8(1),rate=v.getUint16(2,true);if(n<1||n>2||rate<8000||rate>48000)return;const frames=Math.floor((v.byteLength-4)/(2*n));if(!frames)return;const b=audio.createBuffer(n,frames,rate);for(let ch=0;ch<n;ch++){const a=b.getChannelData(ch);for(let i=0;i<frames;i++)a[i]=v.getInt16(4+(i*n+ch)*2,true)/32768;}
 const now=audio.currentTime;if(nextAudio<now||nextAudio>now+.5)nextAudio=now+.12;const source=audio.createBufferSource();source.buffer=b;source.connect(gain);source.start(nextAudio);nextAudio+=frames/rate;
}
async function prepareMic(){const ctx=await context();if(!pressed)return false;if(micStream)return true;if(!window.isSecureContext||!navigator.mediaDevices)throw Error('麦克风需要 HTTPS');const generation=++micGeneration;
 const stream=await navigator.mediaDevices.getUserMedia({audio:{channelCount:1,echoCancellation:true,noiseSuppression:true},video:false});if(!pressed||generation!==micGeneration){stream.getTracks().forEach(t=>t.stop());return false;}micStream=stream;micSource=ctx.createMediaStreamSource(micStream);micNode=ctx.createScriptProcessor(2048,1,1);micMute=ctx.createGain();micMute.gain.value=0;micSource.connect(micNode);micNode.connect(micMute);micMute.connect(ctx.destination);
 micNode.onaudioprocess=event=>{if(!transmitting||!pressed||socket.readyState!==WebSocket.OPEN)return;if(socket.bufferedAmount>32768){stopPtt();notice('网络发送积压，已停止发射。');return;}const input=event.inputBuffer.getChannelData(0);const step=ctx.sampleRate/32000;const values=[];for(;micPosition<input.length;micPosition+=step){const j=Math.floor(micPosition);const fraction=micPosition-j;values.push(input[j]*(1-fraction)+(input[Math.min(j+1,input.length-1)]||0)*fraction);}micPosition-=input.length;const frame=new ArrayBuffer(4+values.length*2);const view=new DataView(frame);view.setUint8(0,242);view.setUint8(1,1);view.setUint16(2,32000,true);values.forEach((x,i)=>view.setInt16(4+i*2,Math.max(-32768,Math.min(32767,Math.round(x*32767))),true));socket.send(frame);};
return true;}
$('ptt').addEventListener('pointerdown',async event=>{event.preventDefault();if(pressed)return;pressed=true;$('ptt').setPointerCapture(event.pointerId);try{if(!await prepareMic()||!pressed)return;micPosition=0;send({op:'pttStart'});}catch(error){stopPtt();notice('麦克风失败：'+error.message);}});
for(const name of ['pointerup','pointercancel','lostpointercapture'])$('ptt').addEventListener(name,()=>stopPtt());
window.addEventListener('blur',stopPtt);document.addEventListener('visibilitychange',()=>{if(document.hidden)stopPtt();});window.addEventListener('pagehide',()=>{stopPtt();if(micStream)micStream.getTracks().forEach(t=>t.stop());});
$('channel').onchange=()=>send({op:'channel',value:Number($('channel').value),vfo:'A'});
$('scan').onclick=()=>send({op:'scan',value:!state.settings?.scan});
$('volume').onchange=()=>send({op:'volume',value:Number($('volume').value)});
$('playback').oninput=()=>{if(gain)gain.gain.value=Number($('playback').value);};
$('listen').onclick=async()=>{try{await context();listening=!listening;send(listening?'audioon':'audiooff');$('listen').textContent=listening?'停止收听':'开启收听';if(!listening&&audio)gain.gain.value=0;else if(gain)gain.gain.value=Number($('playback').value);}catch(error){notice(error.message);}};
$('logout').onclick=async()=>{stopPtt();clearTimeout(retry);await fetch('/logout',{method:'POST'});location.href='/login';};
setInterval(()=>{if(document.hidden||!socket||socket.readyState!==WebSocket.OPEN)return;if(Date.now()-lastMessageAt>45000){try{socket.close(4000,'心跳超时');}catch(_){}return;}if(Date.now()-lastStateAt>15000){try{socket.close(4002,'Windows 状态响应超时');}catch(_){}return;}if(!send({op:'state'})){try{socket.close(4001,'发送失败');}catch(_){}}},3000);
function refreshConnection(reason){stopPtt();clearTimeout(retry);retry=null;const previous=socket;if(previous&&previous.readyState<WebSocket.CLOSING){try{previous.close(4001,reason);}catch(_){}}open();}
window.addEventListener('offline',()=>{stopPtt();$('connection').textContent='网络已断开，等待网络恢复';if(socket&&socket.readyState<WebSocket.CLOSING)try{socket.close(4001,'网络离线');}catch(_){}});
window.addEventListener('online',()=>refreshConnection('网络已恢复'));
window.addEventListener('pageshow',event=>{if(event.persisted)refreshConnection('页面已恢复');});
document.addEventListener('visibilitychange',()=>{if(document.hidden){stopPtt();return;}if(!socket||socket.readyState>=WebSocket.CLOSING){clearTimeout(retry);retry=null;open();}else if(socket.readyState===WebSocket.OPEN){lastMessageAt=lastStateAt=Date.now();if(!send({op:'state'}))refreshConnection('页面已恢复');}});
open();
</script></body></html>''';
