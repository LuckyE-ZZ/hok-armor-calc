// 用 CDP 做移动端仿真截图（无 puppeteer 依赖，node 自带 WebSocket）
// 用法: node _shot.mjs <app.html> <tab> <out.png> [宽] [高]
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

const CHROME = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const PORT = 9300 + Math.floor(Math.random() * 600);
const [file, tab, out, W, H] = process.argv.slice(2);
const width = Number(W || 390), height = Number(H || 844);
const url = 'file:///' + path.resolve(file).replace(/\\/g, '/');

const tmp = path.join(process.env.TEMP || 'C:\\Windows\\Temp', 'hokshot-' + Date.now());
fs.mkdirSync(tmp, { recursive: true });

const chrome = spawn(CHROME, [
  '--headless=new', '--disable-gpu', '--hide-scrollbars',
  '--remote-debugging-port=' + PORT,
  '--user-data-dir=' + tmp,
  '--no-first-run', '--no-default-browser-check',
  'about:blank'
], { stdio: 'ignore' });

const sleep = ms => new Promise(r => setTimeout(r, ms));

async function waitVersion() {
  for (let i = 0; i < 80; i++) {
    try {
      const r = await fetch(`http://127.0.0.1:${PORT}/json/version`);
      if (r.ok) return await r.json();
    } catch { }
    await sleep(150);
  }
  throw new Error('chrome 没起来');
}

const ver = await waitVersion();
const ws = new WebSocket(ver.webSocketDebuggerUrl);
await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });

let seq = 0;
const pending = new Map();
ws.onmessage = ev => {
  const m = JSON.parse(ev.data);
  if (m.method === 'Runtime.exceptionThrown') {
    const d = m.params.exceptionDetails;
    console.log('EXCEPTION:', d.text, (d.exception && d.exception.description || '').split('\n')[0]);
  }
  if (m.id && pending.has(m.id)) {
    const { res, rej } = pending.get(m.id);
    pending.delete(m.id);
    m.error ? rej(new Error(JSON.stringify(m.error))) : res(m.result);
  }
};
function send(method, params = {}, sessionId) {
  const id = ++seq;
  return new Promise((res, rej) => {
    pending.set(id, { res, rej });
    ws.send(JSON.stringify({ id, method, params, sessionId }));
  });
}

const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });

await send('Page.enable', {}, sessionId);
await send('Runtime.enable', {}, sessionId);
await send('Emulation.setDeviceMetricsOverride', {
  width, height, deviceScaleFactor: 2, mobile: true
}, sessionId);
await send('Emulation.setTouchEmulationEnabled', { enabled: true, maxTouchPoints: 5 }, sessionId);
await send('Page.navigate', { url }, sessionId);
await sleep(1200);

if (tab && tab !== '-') {
  await send('Runtime.evaluate', {
    expression: `window.setTab && window.setTab(${JSON.stringify(tab)}); 'ok'`
  }, sessionId);
  await sleep(600);
}

const extra = process.env.SHOT_JS;
if (extra) {
  await send('Runtime.evaluate', { expression: extra }, sessionId);
  await sleep(500);
}

if (process.env.TOUCH) {
  // 真·触摸拖动曲线：CDP 合成 touch 事件 -> 浏览器派发 pointer 事件
  const box = await send('Runtime.evaluate', {
    expression: `(function(){var r=document.getElementById('cv').getBoundingClientRect();return JSON.stringify({x:r.left,y:r.top,w:r.width,h:r.height});})()`,
    returnByValue: true
  }, sessionId);
  const b = JSON.parse(box.result.value);
  const y = b.y + b.h / 2;
  const from = b.x + 60, to = b.x + b.w - 70;
  const tp = x => [{ x, y, radiusX: 8, radiusY: 8, force: 1, id: 1 }];
  await send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: tp(from) }, sessionId);
  const steps = 12;
  for (let i = 1; i <= steps; i++) {
    await sleep(24);
    await send('Input.dispatchTouchEvent', {
      type: 'touchMove', touchPoints: tp(from + (to - from) * i / steps)
    }, sessionId);
  }
  await sleep(60);
  const mid = await send('Runtime.evaluate', {
    expression: `JSON.stringify({base:document.querySelectorAll('.numwrap input')[0].value,pct:document.getElementById('rPct').textContent})`,
    returnByValue: true
  }, sessionId);
  await send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] }, sessionId);
  await sleep(120);
  const after = await send('Runtime.evaluate', {
    expression: `JSON.stringify({sheet:document.getElementById('sheet').classList.contains('on'),sel:String(window.getSelection&&window.getSelection()).slice(0,20)})`,
    returnByValue: true
  }, sessionId);
  console.log('TOUCH-DRAG:', mid.result.value, 'after:', after.result.value);
}

if (process.env.EVAL) {
  const r = await send('Runtime.evaluate', {
    expression: process.env.EVAL, returnByValue: true, awaitPromise: true
  }, sessionId);
  console.log('EVAL:', JSON.stringify(r.result ? r.result.value : r, null, 0));
}

const shot = await send('Page.captureScreenshot', {
  format: 'png', captureBeyondViewport: process.env.FULL === '1'
}, sessionId);
fs.writeFileSync(out, Buffer.from(shot.data, 'base64'));
console.log('saved', out, fs.statSync(out).size, 'bytes');

ws.close();
try { spawnSync('taskkill', ['/F', '/T', '/PID', String(chrome.pid)], { stdio: 'ignore' }); } catch { }
await sleep(200);
process.exit(0);
