// Runs the real mobile page script against a simulated DOM/audio/socket only.
// No microphone, network, Bluetooth, or radio is opened by this test.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const source = fs.readFileSync(path.join(__dirname, '../lib/services/web/remote_mobile_page.dart'), 'utf8');
const script = source.split('<script>')[1].split('</script>')[0];
const elements = new Map();
function element(id) {
  if (!elements.has(id)) elements.set(id, {
    value: id === 'playback' ? '0.8' : '', textContent: '', disabled: false,
    handlers: {}, classList: { add() {}, remove() {} },
    addEventListener(name, handler) { this.handlers[name] = handler; },
    replaceChildren(...children) { this.children = children; }, setPointerCapture() {},
  });
  return elements.get(id);
}
const documentEvents = {}, windowEvents = {};
let fakeNow = 1_000_000, heartbeat;
class FakeDate extends Date { static now() { return fakeNow; } }
let resolvePermission, stopped = 0, processor;
const stream = { getTracks: () => [{ stop() { stopped++; } }] };
const audioNode = () => ({ connect() {}, disconnect() {}, gain: { value: 1 } });
class AudioContext {
  constructor() { this.sampleRate = 48000; this.state = 'running'; this.currentTime = 0; this.destination = {}; }
  async resume() {}
  createGain() { return audioNode(); }
  createMediaStreamSource() { return audioNode(); }
  createScriptProcessor() { processor = audioNode(); return processor; }
}
class WebSocket {
  static OPEN = 1;
  static CLOSING = 2;
  static sockets = [];
  constructor() { this.readyState = 1; this.bufferedAmount = 0; this.sent = []; WebSocket.sockets.push(this); }
  send(data) { this.sent.push(data); }
  close(code = 1000) { this.readyState = 3; this.onclose?.({ code }); }
}
const document = { hidden: false, getElementById: element, createElement: () => ({}), activeElement: null,
  addEventListener: (name, f) => documentEvents[name] = f };
const context = { document, WebSocket, ArrayBuffer, DataView, Float32Array, Date: FakeDate,
  window: { isSecureContext: true, AudioContext, addEventListener: (name, f) => windowEvents[name] = f },
  location: { protocol: 'https:', host: 'radio.example' },
  navigator: { onLine: true, mediaDevices: { getUserMedia: () => new Promise(r => resolvePermission = r) } },
  setInterval(handler) { heartbeat = handler; return 1; }, setTimeout() { return 2; }, clearTimeout() {}, fetch: async () => ({ redirected: false }),
};
vm.runInNewContext(script, context);
const socket = WebSocket.sockets[0];
const state = { connected: true, audio: true, txAllowed: true, txOwner: null,
  settings: { channelA: 0 }, channels: [{ channelId: 0, name: 'Test', rxFreq: 145000000 }] };
function update(owner = null) { socket.onmessage({ data: 'remote:' + JSON.stringify({ clientId: 1, state: { ...state, txOwner: owner } }) }); }
const press = () => element('ptt').handlers.pointerdown({ preventDefault() {}, pointerId: 1 });
const wait = () => new Promise(r => setImmediate(r));
const commands = () => socket.sent.filter(v => typeof v === 'string' && v.startsWith('remote:')).map(v => JSON.parse(v.slice(7)).op);

(async () => {
  socket.onopen(); update();
  assert.equal(element('ptt').disabled, false);
  // Releasing while the permission dialog is still pending cannot start TX.
  const cancelled = press(); await wait();
  element('ptt').handlers.pointerup(); resolvePermission(stream); await cancelled;
  assert.equal(commands().includes('pttStart'), false);
  assert.equal(stopped, 1);
  // PCM cannot be forwarded before the host grants exclusive ownership.
  const started = press(); await wait(); resolvePermission(stream); await started;
  assert.equal(commands().at(-1), 'pttStart');
  const event = { inputBuffer: { getChannelData: () => new Float32Array(2048).fill(0.5) } };
  processor.onaudioprocess(event);
  assert.equal(socket.sent.filter(v => v instanceof ArrayBuffer).length, 0);
  update(1); processor.onaudioprocess(event);
  const frames = socket.sent.filter(v => v instanceof ArrayBuffer);
  assert.equal(frames.length, 1);
  const pcm = new DataView(frames[0]);
  assert.equal(pcm.getUint8(0), 0xf2);
  assert.equal(pcm.getUint16(2, true), 32000);
  assert.equal(pcm.getInt16(4, true), 16384);
  assert.ok(frames[0].byteLength > 2700 && frames[0].byteLength < 2800);
  // Backgrounding stops both PTT and the microphone tracks.
  document.hidden = true; documentEvents.visibilitychange();
  assert.equal(commands().at(-1), 'pttStop');
  assert.equal(stopped, 2);
  assert.equal(element('ptt').textContent, '按住讲话');
  // Returning from a long background pause refreshes liveness before the next
  // heartbeat, so it cannot close a healthy socket using a stale timestamp.
  document.hidden = true; documentEvents.visibilitychange();
  fakeNow += 60_000;
  document.hidden = false; documentEvents.visibilitychange();
  heartbeat();
  assert.equal(socket.readyState, WebSocket.OPEN);
  assert.equal(commands().at(-1), 'state');
  // A mobile browser can keep an apparently open socket after Wi-Fi/mobile
  // network handoff. Online and BFCache restore explicitly replace it.
  windowEvents.online();
  assert.equal(WebSocket.sockets.length, 2);
  assert.equal(socket.readyState, 3);
  const afterNetworkChange = WebSocket.sockets[1];
  afterNetworkChange.onopen();
  windowEvents.pageshow({ persisted: true });
  assert.equal(WebSocket.sockets.length, 3);
  assert.equal(afterNetworkChange.readyState, 3);
  const afterPageRestore = WebSocket.sockets[2];
  afterPageRestore.onopen(); update();
  // Incoming audio or other traffic must not mask a stalled control-state
  // heartbeat; after 15 seconds without a state response the socket is reset.
  afterPageRestore.onmessage({ data: new ArrayBuffer(8) });
  fakeNow += 16_000;
  heartbeat();
  assert.equal(afterPageRestore.readyState, 3);
  assert.match(element('connection').textContent, /Windows 状态响应超时（代码 4002）/);
  console.log('Mobile page tests passed: permission cancellation, ownership gating, PCM resampling, background stop, network handoff, BFCache restore and state-heartbeat recovery.');
})().catch(error => { console.error(error); process.exitCode = 1; });
