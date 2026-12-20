// Surface Embed <webview> probe – throwaway test app. Plain JS, no packages.
// LINUX COPY of ../probe-app (macOS). Changes are marked with 'LINUX:'.
const { app, BrowserWindow, session, Menu, WebContentsView, ipcMain, nativeImage, webContents } = require('electron');
const path = require('path'), fs = require('fs'), os = require('os'), http = require('http');
const { execFile, spawn } = require('child_process');

const arg = (n, d) => { const a = process.argv.find((x) => x.startsWith('--' + n + '=')); return a ? a.split('=').slice(1).join('=') : d; };
const OUT = arg('out');
const TAG = arg('tag', 'run');
const CHECKS = arg('checks', '1').split(',');
const TMP = fs.mkdtempSync(path.join(fs.realpathSync(arg('tmp', os.tmpdir())), 'se-probe-'));
const SHOTS = path.join(OUT, 'shots'); fs.mkdirSync(SHOTS, { recursive: true });
const GEN = path.join(__dirname, 'gen'); fs.mkdirSync(GEN, { recursive: true });
app.setPath('userData', path.join(TMP, 'userData'));

const R = { tag: TAG, started: new Date().toISOString(), argv: process.argv.slice(1), versions: process.versions, arch: process.arch, tmp: TMP, checks: {}, events: [] };
const save = () => fs.writeFileSync(path.join(OUT, `results-${TAG}.json`), JSON.stringify(R, null, 1));
const log = (...a) => { console.log('[probe]', ...a); };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function waitFor(fn, timeout = 8000, step = 25) { const t0 = Date.now(); for (;;) { let v; try { v = await fn(); } catch { v = false; } if (v) return v; if (Date.now() - t0 > timeout) return null; await sleep(step); } }
const run = (cmd, args, opts = {}) => new Promise((res) => execFile(cmd, args, { timeout: 90000, maxBuffer: 64 * 1024 * 1024, ...opts }, (err, stdout, stderr) => res({ err: err ? String(err.message).slice(0, 400) : null, stdout, stderr })));

// ---------- guest test page ----------
const GUEST_HTML = `<!doctype html><html><head><meta charset="utf-8"><title>SE probe guest</title><style>
html,body{margin:0;height:100%;overflow:hidden;font:14px -apple-system,sans-serif;background:#f4f4f4;color:#111}
#L{position:fixed;left:0;top:0;bottom:0;width:8px;background:#ff00ff}
#R{position:fixed;right:0;top:0;bottom:0;width:8px;background:#ffff00}
#scroller{position:absolute;left:8px;right:8px;top:0;bottom:0;overflow:auto}
#box{position:absolute;top:120px;left:0;width:60px;height:60px;background:#d00000;animation:mv 2s linear infinite alternate}
@keyframes mv{from{transform:translateX(20px)}to{transform:translateX(420px)}}
#controls{position:absolute;top:200px;left:40px;display:flex;gap:12px;align-items:center}
#tiny{width:10px;height:10px;background:#000}
h1{margin:10px 20px;font-size:20px} p{margin:8px 20px}
</style></head><body><div id="L"></div><div id="R"></div><div id="scroller">
<h1 id="h">Guest heading SEPROBE</h1><p>frame <span id="fc">0</span></p>
<div id="box"></div>
<div id="controls"><input id="gi" placeholder="guest input" aria-label="Guest text field SEPROBE">
<select id="gs" aria-label="Guest select SEPROBE"><option>Alpha</option><option>Beta</option><option>Gamma</option><option>Delta</option></select>
<button id="gb">Guest button SEPROBE</button> <a id="ga" href="#x">Guest link SEPROBE</a> <div id="tiny"></div></div>
<div style="margin-top:300px">${Array.from({ length: 40 }, (_, i) => `<p>Scrolling paragraph ${i + 1} – lorem ipsum dolor sit amet.</p>`).join('')}</div>
</div><script>
window.__frames=0;window.__clicks=[];window.__keys=[];window.__resizes=0;window.__moves=0;window.__wheels=0;
const fc=document.getElementById('fc');
(function f(){__frames++;fc.textContent=__frames;requestAnimationFrame(f)})();
window.__ticks=0;setInterval(()=>__ticks++,50);
addEventListener('resize',()=>__resizes++);
addEventListener('mousemove',()=>__moves++,true);
addEventListener('wheel',()=>__wheels++,{capture:true,passive:true});
addEventListener('click',e=>__clicks.push({id:e.target.id||e.target.tagName,x:e.clientX,y:e.clientY,t:Date.now()}),true);
addEventListener('keydown',e=>__keys.push({key:e.key,ctrl:e.ctrlKey,meta:e.metaKey,shift:e.shiftKey,target:e.target.id||e.target.tagName}),true);
window.rect=s=>{const r=document.querySelector(s).getBoundingClientRect();return{x:r.x,y:r.y,w:r.width,h:r.height}};
window.active=()=>document.activeElement?(document.activeElement.id||document.activeElement.tagName):null;
window.stat=()=>({frames:__frames,ticks:__ticks,resizes:__resizes,moves:__moves,wheels:__wheels,clicks:__clicks.length,iw:innerWidth,ih:innerHeight,dpr:devicePixelRatio,vis:document.visibilityState,focus:document.hasFocus(),scrollTop:document.getElementById('scroller').scrollTop});
</script></body></html>`;

let PORT = 0, GUEST = '';
const server = http.createServer((req, res) => {
  if (req.url.startsWith('/slow')) { setTimeout(() => { res.writeHead(200, { 'content-type': 'text/html' }); res.end(GUEST_HTML); }, 400); return; }
  res.writeHead(200, { 'content-type': 'text/html', 'cache-control': 'no-store' }); res.end(GUEST_HTML);
});

// ---------- host page variants (CSP) ----------
const ERFANA_CSP = "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; font-src 'self' data:; img-src 'self' https: data:;";
const CSPS = {
  none: null,
  erfana: ERFANA_CSP,
  'erfana+object-none': ERFANA_CSP + " object-src 'none';",
  'erfana+object-self': ERFANA_CSP + " object-src 'self';",
  'erfana+frame-none': ERFANA_CSP + " frame-src 'none'; child-src 'none';",
  'default-none': "default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline';",
  'default-none+object-self': "default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; object-src 'self';",
  'default-none+object-star': "default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; object-src *;"
};
const hostHtml = (csp) => `<!doctype html><html><head><meta charset="utf-8">${csp ? `<meta http-equiv="Content-Security-Policy" content="${csp}">` : ''}<title>SE probe host</title><style>
html,body{margin:0;height:100%;overflow:hidden;background:#101830;color:#fff;font:13px -apple-system,sans-serif}
#toolbar{position:absolute;top:0;left:0;right:0;height:40px;background:#303030;display:flex;align-items:center;gap:8px;padding:0 8px;box-sizing:border-box}
#row{position:absolute;top:40px;left:0;right:0;bottom:40px;display:flex}
#panel{width:700px;background:#00ff00;position:relative;overflow:hidden;flex:none}
#scaler{width:100%;height:100%;transform-origin:0 0}
#side{flex:1;background:#203060;border-left:8px solid #00ffff;padding:8px}
#footer{position:absolute;bottom:0;left:0;right:0;height:40px;background:#303030;display:flex;align-items:center;padding:0 8px;box-sizing:border-box}
#overlay{position:absolute;left:20px;top:90px;width:480px;height:200px;background:rgba(0,120,255,.5);display:none;z-index:10;box-sizing:border-box;border:2px solid #fff}
#overlay div{padding:6px 12px;color:#fff;font-weight:600}
</style></head><body>
<div id="toolbar"><button id="hostBtnA">Host A</button><input id="hostInput" placeholder="host input"><span>host toolbar</span></div>
<div id="row"><div id="panel"><div id="scaler"></div><div id="overlay"><div>HOST MENU OVERLAY (DOM)</div><div>Menu item one</div><div>Menu item two</div></div></div><div id="side">side panel</div></div>
<div id="footer"><button id="hostBtnB">Host B</button></div>
<script src="../host.js"></script></body></html>`;
for (const k in CSPS) fs.writeFileSync(path.join(GEN, `host-${k.replace(/[^a-z0-9]/gi, '_')}.html`), hostHtml(CSPS[k]));
const hostFile = (k) => path.join(GEN, `host-${k.replace(/[^a-z0-9]/gi, '_')}.html`);

// ---------- window + gate ----------
let projectSession, PROFILE_DIR;
const gateLog = [];
function makeWindow(cspKey = 'erfana', bounds = { x: 120, y: 90, width: 1400, height: 900 }) {
  const win = new BrowserWindow({
    ...bounds, useContentSize: true, show: true, title: 'SE probe ' + cspKey,
    webPreferences: { sandbox: true, contextIsolation: true, nodeIntegration: false, webviewTag: true, preload: path.join(__dirname, 'preload.js') }
  });
  const wc = win.webContents;
  wc.on('will-attach-webview', (e, webPreferences, params) => {
    const rec = { src: params.src, hadPreload: !!(webPreferences.preload || webPreferences.preloadURL), partition: params.partition, nodeintegration: params.nodeintegration, allowed: true };
    delete webPreferences.preload; delete webPreferences.preloadURL;
    webPreferences.nodeIntegration = false; webPreferences.nodeIntegrationInSubFrames = false;
    webPreferences.contextIsolation = true; webPreferences.sandbox = true; webPreferences.webSecurity = true;
    webPreferences.allowRunningInsecureContent = false; webPreferences.experimentalFeatures = false;
    delete webPreferences.partition; delete params.partition;
    webPreferences.session = projectSession;
    let ok = false;
    try { const u = new URL(params.src); ok = (u.protocol === 'http:' && u.hostname === '127.0.0.1' && String(u.port) === String(PORT)) || (u.protocol === 'https:' && (u.hostname === 'example.com' || u.hostname === arg('allow-host', ''))); } catch { ok = false; }
    if (!ok) { rec.allowed = false; e.preventDefault(); }
    gateLog.push(rec);
  });
  wc.on('console-message', (e) => { const m = e.message || ''; if (/Content Security|Refused|plugin|object-src|webview/i.test(m)) R.events.push({ t: 'host-console', csp: cspKey, m: m.slice(0, 300) }); });
  wc.on('render-process-gone', (e, d) => R.events.push({ t: 'host-render-process-gone', d }));
  // --emulate-fix3=1: app-level stand-in for fixes/3-guest-lifetime-on-embedder-reload.patch, for builds that
  // do not carry the patch. Same rule as the patch: when the host's main document is replaced, destroy the
  // guests that document was hosting. (The patch itself does this inside Electron's guest-view-manager.)
  if (arg('emulate-fix3', '0') === '1') {
    const sweep = (why) => {
      for (const g of webContents.getAllWebContents()) {
        if (g.getType() !== 'webview' || g.isDestroyed() || g.hostWebContents !== wc) continue;
        R.events.push({ t: 'emulate-fix3-destroy', why, guest: g.id });
        if (typeof g.destroy === 'function') g.destroy(); else g.close();
      }
    };
    wc.on('did-frame-navigate', (e, url, code, text, isMainFrame) => { if (isMainFrame) sweep('did-frame-navigate'); });
    wc.on('render-process-gone', () => sweep('render-process-gone'));
  }
  return win;
}
app.on('child-process-gone', (e, d) => R.events.push({ t: 'child-process-gone', d }));
app.on('render-process-gone', (e, w, d) => R.events.push({ t: 'app-render-process-gone', d }));
app.on('web-contents-created', (e, wc) => wc.on('render-process-gone', (e2, d) => R.events.push({ t: 'wc-render-process-gone', type: wc.getType(), d })));

const H = (win, js) => win.webContents.executeJavaScript(js, true);
const G = (g, js) => g.executeJavaScript(js, true);
async function newWebview(win, src, attrs = {}, timeout = 8000) {
  let guest = null;
  const on = (e, g) => { guest = g; };
  win.webContents.once('did-attach-webview', on);
  await H(win, `mk(${JSON.stringify(src)}, ${JSON.stringify(attrs)})`);
  await waitFor(() => guest, timeout);
  win.webContents.removeListener('did-attach-webview', on);
  if (!guest) return null;
  await waitFor(async () => !guest.isDestroyed() && !guest.isLoading() && /^https?:/.test(guest.getURL()) && (await G(guest, 'document.readyState')) === 'complete', timeout);
  return guest;
}
async function cdpClick(win, x, y) {
  const d = win.webContents.debugger;
  if (!d.isAttached()) d.attach('1.3');
  await d.sendCommand('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y });
  await d.sendCommand('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1 });
  await d.sendCommand('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 });
}
function sieClick(win, x, y) {
  const wc = win.webContents;
  wc.sendInputEvent({ type: 'mouseMove', x, y });
  wc.sendInputEvent({ type: 'mouseDown', x, y, button: 'left', clickCount: 1 });
  wc.sendInputEvent({ type: 'mouseUp', x, y, button: 'left', clickCount: 1 });
}
// guest element centre -> host viewport coords (handles CSS transform on the container)
async function guestPoint(win, g, sel) {
  const gr = await G(g, `rect(${JSON.stringify(sel)})`);
  const wr = await H(win, `(()=>{const w=document.querySelector('webview');const r=w.getBoundingClientRect();return{x:r.x,y:r.y,w:r.width,h:r.height,ow:w.offsetWidth,oh:w.offsetHeight}})()`);
  const s = wr.w / wr.ow;
  return { x: Math.round(wr.x + (gr.x + gr.w / 2) * s), y: Math.round(wr.y + (gr.y + gr.h / 2) * s), gx: gr.x + gr.w / 2, gy: gr.y + gr.h / 2, scale: s };
}
const winId = (win) => win.getMediaSourceId().split(':')[1];
async function shot(win, name) { const img = await win.webContents.capturePage(); fs.writeFileSync(path.join(SHOTS, name + '.png'), img.toPNG()); return img; }
// LINUX: OS-level screenshots are read from the X server (Xvfb) with xwd. X11 run: the app's own X window.
// Wayland run: the X window that the weston compositor draws its output into (kiosk shell: the app window fills that output).
const WAYLAND = !process.env.DISPLAY && !!process.env.WAYLAND_DISPLAY;
const XENV = { ...process.env, DISPLAY: process.env.PROBE_X_DISPLAY || process.env.DISPLAY };
const grabId = (win) => (WAYLAND ? process.env.PROBE_WESTON_XID : winId(win));
const xwdGrab = (win, f) => run('xwd', ['-silent', '-id', grabId(win), '-out', f], { env: XENV });
const xwd2png = async (f) => { const r = await run('convert', ['xwd:' + f + '.xwd', 'png:' + f], { env: XENV }); try { fs.unlinkSync(f + '.xwd'); } catch {} return r; };
async function osGrab(win, f) { let r = await xwdGrab(win, f + '.xwd'); if (!r.err) r = await xwd2png(f); return r; }
// screen position of the page's top-left corner (for real X pointer events)
const origin = (win) => (WAYLAND ? { x: +(process.env.PROBE_WESTON_X || 0), y: +(process.env.PROBE_WESTON_Y || 0) } : win.getContentBounds());
async function oshot(win, name) { const f = path.join(SHOTS, name + '.png'); let r; for (let i = 0; i < 5; i++) { r = await osGrab(win, f); if (!r.err && fs.existsSync(f)) return { file: f, img: nativeImage.createFromPath(f), tries: i + 1 }; await sleep(300); } return { err: r.err || 'no file', stderr: r.stderr }; }

// ---------- pixel helpers ----------
function bmp(img) { const s = img.getSize(); const b = img.toBitmap(); const w = Math.round(b.length / 4 / s.height) || s.width; return { b, w: b.length / 4 / s.height, h: s.height, dipW: s.width }; }
function px(m, x, y) { const i = (Math.round(y) * m.w + Math.round(x)) * 4; return [m.b[i + 2], m.b[i + 1], m.b[i]]; }
function cls(c) { const [r, g, b] = c; if (g > 180 && r < 100 && b < 100) return 'green'; if (r > 180 && g > 180 && b < 100) return 'yellow'; if (r < 100 && g > 180 && b > 180) return 'cyan'; if (r > 180 && g < 100 && b > 180) return 'magenta'; return 'o'; }
// analyse a row: counts of marker colours. yCss is the y in content CSS px; topOffset in image px for title bar.
function analyseRow(m, yImg) {
  const o = { green: 0, yellow: 0, cyan: 0, magenta: 0, yellowLast: -1, cyanFirst: -1, magentaFirst: -1 };
  for (let x = 0; x < m.w; x++) { const k = cls(px(m, x, yImg)); if (k === 'o') continue; o[k]++; if (k === 'yellow') o.yellowLast = x; if (k === 'cyan' && o.cyanFirst < 0) o.cyanFirst = x; if (k === 'magenta' && o.magentaFirst < 0) o.magentaFirst = x; }
  return o;
}
function analyseFrame(img, contentH, ysCss) {
  const m = bmp(img); const scale = m.w / 1400; const top = m.h - contentH * scale;
  let worst = null;
  for (const y of ysCss) { const a = analyseRow(m, top + y * scale); a.scale = scale; a.adj = a.yellowLast >= 0 && a.cyanFirst >= 0 ? a.cyanFirst - a.yellowLast - 1 : null; if (!worst || a.green > worst.green || (a.green === worst.green && a.yellow < worst.yellow)) worst = a; }
  return worst;
}
function stats(ts) {
  const d = []; for (let i = 1; i < ts.length; i++) d.push(ts[i] - ts[i - 1]);
  const s = [...d].sort((a, b) => a - b); const q = (p) => s[Math.min(s.length - 1, Math.floor(p * s.length))];
  const med = q(0.5); let dropped = 0; for (const x of d) dropped += Math.max(0, Math.round(x / med) - 1);
  return { frames: ts.length, p50: +med.toFixed(2), p95: +q(0.95).toFixed(2), p99: +q(0.99).toFixed(2), max: +s[s.length - 1].toFixed(2), droppedVsMedian: dropped, over1_5xMedian: d.filter((x) => x > med * 1.5).length, fps: +(1000 * d.length / (ts[ts.length - 1] - ts[0])).toFixed(1) };
}

// ---------- OS keyboard (guarded: only when our app is frontmost) ----------
// LINUX: xdotool (XTEST) instead of osascript. In the Wayland run the keys go to weston's X window, and weston passes them on as Wayland input.
async function osFront() { if (WAYLAND) return { ok: true, how: 'wayland: the app is the only client of the compositor' }; const r = await run('xdotool', ['getactivewindow', 'getwindowpid'], { env: XENV }); const pid = String(r.stdout || '').trim(); return { ok: pid === String(process.pid), how: 'x11 active window pid ' + pid + (r.err ? ' ' + r.err : '') }; }
async function xdo(args) { const fr = await osFront(); if (!fr.ok) return 'not-frontmost:' + fr.how; const r = await run('xdotool', args.map(String), { env: XENV }); return r.err ? 'ERR ' + (r.stderr || r.err).trim().slice(0, 200) : 'sent'; }
const parkPointer = () => run('xdotool', ['mousemove', '1900', '1070'], { env: XENV });
async function bringFront(win) { app.focus({ steal: true }); win.show(); win.focus(); await sleep(400); }

// =====================================================================
const checks = {};

checks['1'] = async (ctx) => {
  const { win, g } = ctx;
  const dom = await H(win, `(()=>{const wv=document.querySelector('webview');const sr=wv.shadowRoot;const e=sr.querySelector('embed');return{shadowHTML:sr.innerHTML.slice(0,600),contentWindowIn:'contentWindow' in wv,contentWindowType:typeof wv.contentWindow,iframesInShadow:sr.querySelectorAll('iframe').length,embedType:e?e.getAttribute('type'):null,contentId:e?e.getAttribute('data-content-id'):null,windowFrames:window.frames.length}})()`);
  const out = { dom, hostFramesInSubtree: win.webContents.mainFrame.framesInSubtree.length, guestType: g.getType(), guestUrl: g.getURL(), hostPid: win.webContents.getOSProcessId(), guestPid: g.getOSProcessId(), hasTokenMethod: typeof g._getSurfaceEmbedToken, token: null, hostWebContents: g.hostWebContents ? g.hostWebContents.id : null };
  try { out.token = g._getSurfaceEmbedToken(); } catch (e) { out.token = 'ERR ' + e.message; }
  out.tokenMatchesDomContentId = !!out.token && out.token === dom.contentId;
  out.metrics = app.getAppMetrics().map((m) => ({ pid: m.pid, type: m.type, name: m.name, serviceName: m.serviceName }));
  out.allWebContents = webContents.getAllWebContents().map((w) => ({ id: w.id, type: w.getType(), url: w.getURL().slice(0, 60) }));
  out.cmdEnable = app.commandLine.getSwitchValue('enable-features'); out.cmdDisable = app.commandLine.getSwitchValue('disable-features');
  await sleep(300);
  const img = await shot(win, `${TAG}-c1-capturePage`); const m = bmp(img);
  out.capturePagePixelLeftStripe = px(m, 3, 300); out.capturePageLeftStripeIsGuestMagenta = cls(px(m, 3, 300)) === 'magenta';
  const o = await oshot(win, `${TAG}-c1-screencapture`);
  if (o.img) { const mm = bmp(o.img); const top = mm.h - 900 * (mm.w / 1400); out.screencapturePixelLeftStripe = px(mm, 3 * (mm.w / 1400), top + 300 * (mm.w / 1400)); out.screencaptureSize = [mm.w, mm.h]; } else out.screencaptureErr = o;
  return out;
};

checks['2'] = async (ctx) => {
  const { win, g } = ctx; const out = {};
  await H(win, `overlay(true,'auto')`); await sleep(300);
  const s0 = await G(g, 'stat()');
  const a = await shot(win, `${TAG}-c2-overlay-capturePage-a`); const oa = await oshot(win, `${TAG}-c2-overlay-screen-a`);
  await sleep(450);
  const b = await shot(win, `${TAG}-c2-overlay-capturePage-b`); const ob = await oshot(win, `${TAG}-c2-overlay-screen-b`);
  const s1 = await G(g, 'stat()');
  out.guestFramesAdvanced = s1.frames - s0.frames;
  const diff = (i1, i2, isOs) => {
    const m1 = bmp(i1), m2 = bmp(i2); const sc = m1.w / 1400; const top = isOs ? m1.h - 900 * sc : 0;
    // overlay rect in content css px: x 20..500, y 40+90..40+290. animated box row: guest y 120..180 => content y 160..220
    let changed = 0, n = 0; for (let y = 165; y < 215; y += 2) for (let x = 30; x < 490; x += 2) { n++; const p = px(m1, x * sc, top + y * sc), q = px(m2, x * sc, top + y * sc); if (Math.abs(p[0] - q[0]) + Math.abs(p[1] - q[1]) + Math.abs(p[2] - q[2]) > 40) changed++; }
    return { sampled: n, changedPixelsUnderOverlay: changed, overlayOverPageBg: px(m1, 300 * sc, top + 300 * sc), pageBgOutsideOverlay: px(m1, 600 * sc, top + 400 * sc), overlayBorderPixel: px(m1, 21 * sc, top + 250 * sc) };
  };
  out.capturePage = diff(a, b, false);
  out.screencapture = oa.img && ob.img ? diff(oa.img, ob.img, true) : { err: oa.err || ob.err };
  out.expectedBlend = 'rgba(0,120,255,.5) over #f4f4f4 = about [122,182,250]';
  await H(win, `overlay(false)`);
  return out;
};

checks['3'] = async (ctx) => {
  const { win, g } = ctx; const out = { methods: {} };
  const p = await guestPoint(win, g, '#gb'); out.point = p;
  const snap = async () => ({ guestClicks: (await G(g, '__clicks.length')), guestLast: await G(g, '__clicks[__clicks.length-1]||null'), overlayClicks: await H(win, 'hostLog.overlayClicks'), guestMoves: await G(g, '__moves') });
  for (const [name, click] of [['cdp-on-host', (x, y) => cdpClick(win, x, y)], ['sendInputEvent-on-host', async (x, y) => sieClick(win, x, y)]]) {
    const r = {};
    await H(win, `overlay(true,'auto')`); await sleep(150);
    let s0 = await snap(); await click(p.x, p.y); await sleep(300); let s1 = await snap();
    r.overlayOn = { overlayGotClick: s1.overlayClicks - s0.overlayClicks, guestGotClick: s1.guestClicks - s0.guestClicks, guestMoves: s1.guestMoves - s0.guestMoves };
    await H(win, `overlay(true,'none')`); await sleep(150);
    s0 = await snap(); const t0 = Date.now(); await click(p.x, p.y); await sleep(300); s1 = await snap();
    r.pointerEventsNone = { overlayGotClick: s1.overlayClicks - s0.overlayClicks, guestGotClick: s1.guestClicks - s0.guestClicks, guestTarget: s1.guestLast && s1.guestClicks > s0.guestClicks ? s1.guestLast : null, dispatchToGuestMs: s1.guestLast && s1.guestClicks > s0.guestClicks ? s1.guestLast.t - t0 : null, guestMoves: s1.guestMoves - s0.guestMoves };
    await H(win, `overlay(false)`); await sleep(150);
    s0 = await snap(); await click(p.x, p.y); await sleep(300); s1 = await snap();
    r.noOverlay = { guestGotClick: s1.guestClicks - s0.guestClicks, guestTarget: s1.guestClicks > s0.guestClicks ? s1.guestLast : null };
    out.methods[name] = r;
  }
  // wheel scroll routed to guest (CDP on host)
  const d = win.webContents.debugger; const st0 = await G(g, 'stat()');
  await d.sendCommand('Input.dispatchMouseEvent', { type: 'mouseWheel', x: 300, y: 500, deltaX: 0, deltaY: 240 }); await sleep(500);
  const st1 = await G(g, 'stat()'); out.wheel = { guestWheelEvents: st1.wheels - st0.wheels, scrollTopBefore: st0.scrollTop, scrollTopAfter: st1.scrollTop };
  await G(g, `document.getElementById('scroller').scrollTop=0`);
  // click-to-guest latency sample via CDP (Date.now both sides, ms)
  const lat = []; for (let i = 0; i < 20; i++) { const n0 = await G(g, '__clicks.length'); const t0 = Date.now(); await cdpClick(win, p.x, p.y); const ok = await waitFor(async () => (await G(g, '__clicks.length')) > n0, 1000, 5); if (ok) lat.push((await G(g, '__clicks[__clicks.length-1].t')) - t0); }
  lat.sort((a, b) => a - b); out.cdpClickToGuestHandlerMs = { n: lat.length, p50: lat[Math.floor(lat.length / 2)], max: lat[lat.length - 1] };
  return out;
};

checks['4'] = async (ctx) => {
  const { win } = ctx; let g = ctx.g; const out = { display: require('electron').screen.getPrimaryDisplay().displayFrequency, scaleFactor: require('electron').screen.getPrimaryDisplay().scaleFactor };
  const YS = [300, 500, 700];
  const summarise = (arr) => ({ frames: arr.length, framesWithGreenGap: arr.filter((a) => a.green > 0).length, maxGreenGapPx: Math.max(0, ...arr.map((a) => a.green)), framesYellowClipped: arr.filter((a) => a.yellow < 8 * a.scale - 1).length, minYellowPx: Math.min(...arr.map((a) => a.yellow)), framesCyanCovered: arr.filter((a) => a.cyan < 8 * a.scale - 1).length, minCyanPx: Math.min(...arr.map((a) => a.cyan)), framesNotAdjacent: arr.filter((a) => a.adj !== 0).length, distinctEdgeX: new Set(arr.map((a) => a.cyanFirst)).size });
  async function series(mode, statFn) {
    const o = {};
    // A: pure timing
    let s0 = await statFn(); let r = await H(win, `startResize(5000, ${mode === 'wcv'})`); let s1 = await statFn();
    o.timing = stats(r.ts); o.guestDuring = { frames: s1.frames - s0.frames, resizeEvents: s1.resizes - s0.resizes };
    await sleep(300);
    // B: OS screenshots of the real window while resizing
    let done = false; let p = H(win, `startResize(5000, ${mode === 'wcv'})`).then((x) => { done = true; return x; });
    const files = []; let i = 0;
    while (!done) { const f = path.join(SHOTS, `${TAG}-c4-${mode}-os-${String(i++).padStart(3, '0')}.png`); await xwdGrab(win, f + '.xwd'); if (fs.existsSync(f + '.xwd')) files.push(f); }
    r = await p; o.timingWhileOsCapture = stats(r.ts);
    o.osCaptures = files.length; for (const f of files) await xwd2png(f); // LINUX
    const an = files.map((f) => ({ f, a: analyseFrame(nativeImage.createFromPath(f), 900, YS) }));
    o.osShots = summarise(an.map((x) => x.a)); o.osWorst = an.filter((x) => x.a.green > 0 || x.a.adj !== 0 || x.a.yellow < 7 || x.a.cyan < 7).slice(0, 6).map((x) => ({ f: path.basename(x.f), ...x.a }));
    const keep = new Set([...o.osWorst.map((x) => x.f), ...files.filter((_, k) => k % 8 === 0).map((f) => path.basename(f))]);
    for (const f of files) if (!keep.has(path.basename(f))) fs.unlinkSync(f);
    await sleep(300);
    // C: capturePage series (host compositor output)
    if (mode === 'webview') {
      done = false; p = H(win, `startResize(5000, false)`).then((x) => { done = true; return x; });
      const imgs = []; while (!done) imgs.push(await win.webContents.capturePage());
      r = await p; o.timingWhileCapturePage = stats(r.ts);
      const an2 = imgs.map((im) => analyseFrame(im, 900, YS)); o.capturePageShots = summarise(an2);
      const bad = an2.findIndex((a) => a.green > 0 || a.yellow < 7); if (bad >= 0) fs.writeFileSync(path.join(SHOTS, `${TAG}-c4-webview-capturePage-worst.png`), imgs[bad].toPNG());
    }
    return o;
  }
  out.webview = await series('webview', () => G(g, 'stat()'));
  save();
  // stock approach: WebContentsView positioned by setBounds from the renderer's rAF
  try {
    await H(win, 'rm()');
    const view = new WebContentsView({ webPreferences: { sandbox: true, contextIsolation: true, nodeIntegration: false, session: projectSession } });
    win.contentView.addChildView(view);
    const pr = await H(win, `rect('#panel')`); view.setBounds({ x: Math.round(pr.x), y: Math.round(pr.y), width: Math.round(pr.w), height: Math.round(pr.h) });
    let nBounds = 0; const onB = (e, b) => { nBounds++; view.setBounds(b); }; ipcMain.on('probe:bounds', onB);
    await view.webContents.loadURL(GUEST); await sleep(500);
    out.wcv = await series('wcv', () => view.webContents.executeJavaScript('stat()'));
    out.wcv.setBoundsCalls = nBounds;
    ipcMain.removeListener('probe:bounds', onB);
    win.contentView.removeChildView(view); view.webContents.close();
  } catch (e) { out.wcvError = String(e && e.stack || e); }
  ctx.g = await newWebview(win, GUEST);
  return out;
};

checks['5'] = async (ctx) => {
  const { win, g } = ctx; const out = { scales: {} };
  await H(win, `(()=>{document.querySelector('#panel').style.width='1250px';const s=document.querySelector('#scaler');s.style.width='800px';s.style.height='500px';return true})()`);
  await sleep(500);
  const base = await G(g, 'stat()'); out.base = { iw: base.iw, ih: base.ih, dpr: base.dpr };
  for (const s of [1, 0.5, 0.75, 1.5, 1]) {
    const before = await G(g, 'stat()');
    await H(win, `(()=>{document.querySelector('#scaler').style.transform='scale(${s})';return true})()`);
    await sleep(500);
    const after = await G(g, 'stat()'); const r = { guest: { iw: after.iw, ih: after.ih, dpr: after.dpr, resizeEventsCaused: after.resizes - before.resizes } };
    const key = `${s}${out.scales[s] ? '-again' : ''}`;
    const img = await shot(win, `${TAG}-c5-scale-${key}-capturePage`); const m = bmp(img);
    const a = analyseRow(m, 40 + 300 * s); r.pixels = { magentaPx: a.magenta, yellowPx: a.yellow, yellowLastX: a.yellowLast, expectedStripePx: 8 * s, expectedYellowLastX: 800 * s - 1, greenPx: a.green };
    const o = await oshot(win, `${TAG}-c5-scale-${key}-screen`);
    if (o.img) { const mm = bmp(o.img); const top = mm.h - 900; const b = analyseRow(mm, top + 40 + 300 * s); r.screenPixels = { magentaPx: b.magenta, yellowPx: b.yellow, yellowLastX: b.yellowLast }; }
    r.hits = {};
    for (const sel of ['#gb', '#tiny', '#gi', '#ga']) {
      const p = await guestPoint(win, g, sel); const n0 = await G(g, '__clicks.length');
      await cdpClick(win, p.x, p.y); await sleep(200);
      const n1 = await G(g, '__clicks.length'); const last = await G(g, '__clicks[__clicks.length-1]||null');
      r.hits[sel] = n1 > n0 ? { target: last.id, ok: last.id === sel.slice(1), dx: +(last.x - p.gx).toFixed(2), dy: +(last.y - p.gy).toFixed(2), hostPoint: [p.x, p.y] } : { target: null, ok: false, hostPoint: [p.x, p.y] };
    }
    r.activeAfterInputClick = null;
    out.scales[key] = r;
  }
  await H(win, `(()=>{document.querySelector('#panel').style.width='700px';const s=document.querySelector('#scaler');s.style.width='100%';s.style.height='100%';s.style.transform='';return true})()`);
  await G(g, `location.hash=''`);
  await sleep(300);
  return out;
};

checks['5b'] = async (ctx) => { // other ways to scale the page
  const { win, g } = ctx; const out = {};
  const setBox = (w, h, extra = '') => H(win, `(()=>{document.querySelector('#panel').style.width='1250px';const s=document.querySelector('#scaler');s.style.width='${w}px';s.style.height='${h}px';s.style.transform='';s.style.zoom='';${extra};return true})()`);
  const measure = async (name, s, before) => {
    await sleep(600);
    const after = await G(g, 'stat()'); const r = { guest: { iw: after.iw, ih: after.ih, dpr: after.dpr, resizeEventsCaused: after.resizes - before.resizes } };
    const img = await shot(win, `${TAG}-c5b-${name}-${s}-capturePage`); const m = bmp(img); const a = analyseRow(m, 40 + 300 * s);
    r.pixels = { magentaPx: a.magenta, yellowPx: a.yellow, yellowLastX: a.yellowLast, expectedStripePx: 8 * s, expectedYellowLastX: 800 * s - 1 };
    await oshot(win, `${TAG}-c5b-${name}-${s}-screen`);
    const wr = await H(win, `rect('webview')`); r.webviewRect = wr; const k = wr.w / after.iw; r.screenPxPerGuestPx = +k.toFixed(3); r.hits = {};
    for (const sel of ['#gb', '#tiny']) { const gr = await G(g, `rect(${JSON.stringify(sel)})`); const gx = gr.x + gr.w / 2, gy = gr.y + gr.h / 2; const x = Math.round(wr.x + gx * k), y = Math.round(wr.y + gy * k); const n0 = await G(g, '__clicks.length'); await cdpClick(win, x, y); await sleep(200); const n1 = await G(g, '__clicks.length'); const last = await G(g, '__clicks[__clicks.length-1]||null'); r.hits[sel] = n1 > n0 ? { target: last.id, ok: last.id === sel.slice(1), dx: +(last.x - gx).toFixed(2), dy: +(last.y - gy).toFixed(2) } : { target: null, ok: false }; }
    return r;
  };
  await setBox(800, 500); await sleep(500); out.base = await G(g, 'stat()');
  for (const s of [0.5, 1.5]) {
    let b = await G(g, 'stat()'); await setBox(800, 500, `s.style.zoom='${s}'`); out[`css-zoom-${s}`] = await measure('csszoom', s, b); await setBox(800, 500); await sleep(400);
    b = await G(g, 'stat()'); g.setZoomFactor(s); await setBox(800 * s, 500 * s); out[`zoomFactor-plus-resize-${s}`] = await measure('zoomfactor', s, b); g.setZoomFactor(1); await setBox(800, 500); await sleep(400);
    b = await G(g, 'stat()'); const d = g.debugger; d.attach('1.3'); await setBox(800 * s, 500 * s); await d.sendCommand('Emulation.setDeviceMetricsOverride', { width: 800, height: 500, deviceScaleFactor: 0, mobile: false, scale: s }); out[`cdp-emulation-scale-${s}`] = await measure('cdpemu', s, b); await d.sendCommand('Emulation.clearDeviceMetricsOverride'); d.detach(); await setBox(800, 500); await sleep(400);
  }
  await H(win, `(()=>{document.querySelector('#panel').style.width='700px';const s=document.querySelector('#scaler');s.style.width='100%';s.style.height='100%';return true})()`);
  return out;
};

checks['5c'] = async (ctx) => { // transform directly on the <webview> element, and translate-only / rotate
  const { win, g } = ctx; const out = {};
  await H(win, `(()=>{document.querySelector('#panel').style.width='1250px';const s=document.querySelector('#scaler');s.style.width='800px';s.style.height='500px';return true})()`); await sleep(500);
  const t = async (name, css) => { const b = await G(g, 'stat()'); await H(win, `(()=>{const w=document.querySelector('webview');w.style.transformOrigin='0 0';w.style.transform=${JSON.stringify(css)};return true})()`); await sleep(500); const a = await G(g, 'stat()'); out[name] = { iw: a.iw, ih: a.ih, dpr: a.dpr, resizeEvents: a.resizes - b.resizes }; };
  await t('none', ''); await t('scale0.5-on-webview', 'scale(0.5)'); await t('none-again', ''); await t('translate-only', 'translate(40px,20px)'); await t('scaleX0.5', 'scaleX(0.5)'); await t('rotate10', 'rotate(10deg)'); await t('reset', '');
  await H(win, `(()=>{document.querySelector('#panel').style.width='700px';const s=document.querySelector('#scaler');s.style.width='100%';s.style.height='100%';return true})()`);
  return out;
};

checks['6'] = async (ctx) => {
  const { win, g } = ctx; const out = {};
  out.guestSessionIsProjectSession = g.session === projectSession; out.guestSessionIsDefault = g.session === session.defaultSession;
  out.storagePath = g.session.getStoragePath(); out.profileDir = PROFILE_DIR; out.isPersistent = g.session.isPersistent();
  await G(g, `document.cookie='seprobe=cookie1; max-age=3600; path=/'; localStorage.setItem('seprobe','ls1'); true`);
  await sleep(200);
  out.cookieInProjectSession = (await projectSession.cookies.get({ name: 'seprobe' })).map((c) => ({ name: c.name, value: c.value, domain: c.domain }));
  out.cookieInDefaultSession = (await session.defaultSession.cookies.get({ name: 'seprobe' })).length;
  await projectSession.cookies.flushStore(); await sleep(300);
  const walk = (d, dep = 0) => { let o = []; for (const f of fs.readdirSync(d)) { const p = path.join(d, f); const st = fs.statSync(p); if (st.isDirectory()) { if (dep < 2) o = o.concat(walk(p, dep + 1)); } else o.push(path.relative(PROFILE_DIR, p) + ' (' + st.size + ')'); } return o; };
  out.profileFiles = walk(PROFILE_DIR).filter((f) => /Cookies|Local Storage/.test(f)).slice(0, 12);
  const cf = [path.join(PROFILE_DIR, 'Cookies'), path.join(PROFILE_DIR, 'Network', 'Cookies')].find((f) => fs.existsSync(f));
  out.cookieFile = cf || null; out.cookieFileContainsName = cf ? fs.readFileSync(cf).includes('seprobe') : null;
  // gate: hostile attributes are neutralised
  const n0 = gateLog.length;
  const g2 = await newWebview(win, GUEST, { preload: 'file://' + path.join(__dirname, 'evil-preload.js'), nodeintegration: '', partition: 'persist:evil', webpreferences: 'contextIsolation=no,sandbox=no' });
  out.hostile = { gate: gateLog.slice(n0), attached: !!g2 };
  if (g2) { out.hostile.guest = await G(g2, `({evil: typeof window.evil, require: typeof window.require, process: typeof window.process})`); out.hostile.sessionIsProject = g2.session === projectSession; const p = g2.getLastWebPreferences ? g2.getLastWebPreferences() : {}; out.hostile.prefs = { sandbox: p.sandbox, contextIsolation: p.contextIsolation, nodeIntegration: p.nodeIntegration, preload: p.preload || null, partition: p.partition || null }; }
  // gate: forbidden src refused
  const n1 = gateLog.length; const before = webContents.getAllWebContents().length;
  await H(win, `mk('file:///etc/hosts')`); await sleep(1200);
  out.forbidden = { gate: gateLog.slice(n1), webContentsBefore: before, webContentsAfter: webContents.getAllWebContents().length, wvEvents: await H(win, 'hostLog.wvEvents.slice(-3)'), guestTypes: webContents.getAllWebContents().map((w) => w.getType() + ':' + w.getURL().slice(0, 30)) };
  ctx.g = await newWebview(win, GUEST);
  out.main = { sandboxed: await H(win, `typeof require === 'undefined' && typeof process === 'undefined'`), probeBridge: await H(win, 'typeof window.probe'), hostPrefs: (() => { const p = win.webContents.getLastWebPreferences(); return { sandbox: p.sandbox, contextIsolation: p.contextIsolation, nodeIntegration: p.nodeIntegration, webviewTag: p.webviewTag }; })() };
  return out;
};

checks['7'] = async (ctx) => {
  const { win } = ctx; const out = { cycles: [], errors: [] };
  const N = +arg('cycles', '50');
  const modes = ['remove-element', 'navigate-then-remove', 'guest-close', 'set-src-then-remove', 'window-close-in-guest', 'remove-while-loading', 'display-none-then-remove'];
  for (let i = 0; i < N; i++) {
    const mode = modes[i % modes.length]; const rec = { i, mode };
    try {
      const src = mode === 'remove-while-loading' ? `http://127.0.0.1:${PORT}/slow?${i}` : GUEST + '?c=' + i;
      let g;
      if (mode === 'remove-while-loading') { let gg = null; const on = (e, x) => { gg = x; }; win.webContents.once('did-attach-webview', on); await H(win, `mk(${JSON.stringify(src)})`); g = await waitFor(() => gg, 5000); } else g = await newWebview(win, src);
      if (!g) { rec.err = 'no attach'; out.cycles.push(rec); continue; }
      g.debugger.attach('1.3'); rec.attached = g.debugger.isAttached();
      g.debugger.on('detach', (e, reason) => { rec.detachReason = reason; });
      await Promise.all([g.debugger.sendCommand('Page.enable'), g.debugger.sendCommand('Runtime.enable'), g.debugger.sendCommand('Network.enable'), g.debugger.sendCommand('DOM.enable')]).catch((e) => { rec.cmdErr = e.message; });
      g.debugger.sendCommand('Runtime.evaluate', { expression: 'new Promise(r=>setTimeout(r,2000))', awaitPromise: true }).catch(() => {}); // in-flight command at teardown
      if (mode === 'remove-element' || mode === 'remove-while-loading') await H(win, 'rm()');
      else if (mode === 'navigate-then-remove') { g.loadURL(GUEST + '?nav=' + i).catch(() => {}); await sleep(30); await H(win, 'rm()'); }
      else if (mode === 'guest-close') { g.close(); }
      else if (mode === 'set-src-then-remove') { await H(win, `(()=>{const w=document.querySelector('webview');w.src=${JSON.stringify(GUEST + '?s=' + i)};w.remove();return true})()`); }
      else if (mode === 'window-close-in-guest') { G(g, 'window.close()').catch(() => {}); }
      else if (mode === 'display-none-then-remove') { await H(win, `(()=>{document.querySelector('webview').style.display='none';return true})()`); await sleep(60); await H(win, 'rm()'); }
      rec.destroyed = !!(await waitFor(() => g.isDestroyed(), 3000));
      await H(win, 'rm()');
    } catch (e) { rec.err = String(e.message || e).slice(0, 200); out.errors.push(rec.err); }
    out.cycles.push(rec);
    if (i % 10 === 9) { log('cycle', i + 1); R.checks['7-progress'] = { done: i + 1 }; save(); }
  }
  out.done = out.cycles.length; out.allGuestsDestroyed = out.cycles.every((c) => c.destroyed); out.notDestroyed = out.cycles.filter((c) => !c.destroyed).map((c) => c.i + ':' + c.mode + (c.err ? ':' + c.err : ''));
  out.byMode = {}; for (const c of out.cycles) { out.byMode[c.mode] = out.byMode[c.mode] || { n: 0, destroyed: 0, detach: {} }; out.byMode[c.mode].n++; if (c.destroyed) out.byMode[c.mode].destroyed++; out.byMode[c.mode].detach[c.detachReason || 'none'] = (out.byMode[c.mode].detach[c.detachReason || 'none'] || 0) + 1; }
  delete out.cycles;
  out.liveWebContentsAfter = webContents.getAllWebContents().map((w) => w.getType());
  // host reload and window close with a debugger-attached guest
  for (let k = 0; k < 3; k++) { const g = await newWebview(win, GUEST + '?r=' + k); g.debugger.attach('1.3'); await g.debugger.sendCommand('Page.enable'); win.webContents.reload(); await waitFor(async () => !win.webContents.isLoading() && (await H(win, 'typeof mk')) === 'function', 5000); out['hostReload' + k] = { guestDestroyed: !!(await waitFor(() => g.isDestroyed(), 3000)) }; }
  const w2 = makeWindow('erfana', { x: 200, y: 150, width: 800, height: 600 }); await w2.loadFile(hostFile('erfana'));
  const g2 = await newWebview(w2, GUEST); g2.debugger.attach('1.3'); await g2.debugger.sendCommand('Page.enable'); w2.destroy(); out.windowDestroy = { guestDestroyed: !!(await waitFor(() => g2.isDestroyed(), 3000)) };
  out.processEvents = R.events.filter((e) => /gone/.test(e.t));
  out.mainAlive = true;
  ctx.g = await newWebview(win, GUEST);
  out.webviewStillWorksAfter = !!ctx.g && (await G(ctx.g, 'document.title'));
  return out;
};

checks['7b'] = async (ctx) => { // does a host page reload leave the old guest alive?
  const { win } = ctx; const out = { rounds: [] };
  await H(win, 'rm()'); await sleep(300);
  for (const withDebugger of [false, true]) for (let k = 0; k < 2; k++) {
    const g = await newWebview(win, GUEST + '?rl=' + k); if (withDebugger) { g.debugger.attach('1.3'); await g.debugger.sendCommand('Page.enable'); }
    const id = g.id; win.webContents.reload(); await waitFor(async () => !win.webContents.isLoading() && (await H(win, 'typeof mk')) === 'function', 5000);
    const gone = !!(await waitFor(() => g.isDestroyed(), 4000));
    out.rounds.push({ withDebugger, guestId: id, destroyedWithin4s: gone, stillRunning: gone ? null : await G(g, 'stat().frames').catch((e) => 'ERR ' + e.message), hostWebContents: gone ? null : (g.hostWebContents ? g.hostWebContents.id : null) });
  }
  await sleep(3000);
  out.webContentsAfter = webContents.getAllWebContents().map((w) => w.getType() + '#' + w.id);
  out.leakedGuests = webContents.getAllWebContents().filter((w) => w.getType() === 'webview').length;
  out.metricsTabs = app.getAppMetrics().filter((m) => m.type === 'Tab').length;
  for (const w of webContents.getAllWebContents()) if (w.getType() === 'webview') w.close();
  await sleep(500); out.afterManualClose = webContents.getAllWebContents().map((w) => w.getType() + '#' + w.id);
  ctx.g = await newWebview(win, GUEST);
  return out;
};

checks['7c'] = async (ctx) => { // recipe from electron/electron#53819: debugger attached from creation, CDP every 20 ms, remount every 1.5 s, heavy site
  const { win } = ctx; const out = { remounts: 0, guestsSeen: 0, attachErrors: 0, cdpSent: 0, cdpFailed: 0 };
  const site = arg('heavy-site', GUEST); out.site = site; const N = +arg('cycles', '50');
  const onCreated = (_e, contents) => {
    if (contents.getType() !== 'webview') return; out.guestsSeen++;
    try { contents.debugger.attach('1.3'); } catch { out.attachErrors++; }
    let n = 0;
    const timer = setInterval(() => {
      if (contents.isDestroyed()) { clearInterval(timer); return; }
      if (!contents.debugger.isAttached()) { try { contents.debugger.attach('1.3'); } catch { return; } }
      const p = (n % 10 === 0) ? contents.debugger.sendCommand('Runtime.enable') : contents.debugger.sendCommand('Runtime.evaluate', { expression: '1+1' });
      out.cdpSent++; p.catch((e) => { out.cdpFailed++; (out.cdpErrors = out.cdpErrors || []).push(String(e && e.message).slice(0, 200)); }); // G3 Linux: record why n++;
    }, 20);
    contents.on('destroyed', () => clearInterval(timer));
  };
  app.on('web-contents-created', onCreated);
  await H(win, `mk(${JSON.stringify(site)})`);
  for (let i = 0; i < N; i++) {
    await sleep(1500);
    await H(win, `(()=>{const old=document.querySelector('webview');const fresh=document.createElement('webview');fresh.id='wv';fresh.src=${JSON.stringify(site)};fresh.style.cssText='width:100%;height:100%';old.replaceWith(fresh);return true})()`);
    out.remounts++; if (i % 10 === 9) { log('remount', i + 1); R.checks['7c-progress'] = { ...out }; save(); }
  }
  await sleep(1500);
  app.removeListener('web-contents-created', onCreated);
  out.liveGuests = webContents.getAllWebContents().filter((w) => w.getType() === 'webview').length;
  out.lastGuestUrl = (webContents.getAllWebContents().find((w) => w.getType() === 'webview') || { getURL: () => null }).getURL();
  out.processEvents = R.events.filter((e) => /gone/.test(e.t)); out.mainAlive = true;
  await H(win, 'rm()'); await sleep(500);
  ctx.g = await newWebview(win, GUEST);
  return out;
};

checks['8'] = async (ctx) => {
  const { win, g } = ctx; const out = {};
  const counters = { menuFind: 0, guestBeforeInput: [], hostBeforeInput: [], hostShortcutHandled: 0 }; let swallow = false;
  // LINUX: a menu bar added to a fullscreen (kiosk-shell) Wayland window makes this build abort with a Wayland protocol error, so the menu can be switched off
  if (!process.env.PROBE_NO_MENU) Menu.setApplicationMenu(Menu.buildFromTemplate([{ label: 'Probe', submenu: [{ label: 'Find', accelerator: 'CmdOrCtrl+F', click: () => counters.menuFind++ }, { role: 'quit' }] }]));
  const gbi = (e, i) => { if (i.type === 'keyDown') { counters.guestBeforeInput.push(((i.control || i.meta) ? 'Mod+' : '') + (i.shift ? 'Shift+' : '') + i.key); if (swallow && (i.control || i.meta) && i.key.toLowerCase() === 'f') { e.preventDefault(); counters.hostShortcutHandled++; } } };
  const hbi = (e, i) => { if (i.type === 'keyDown') counters.hostBeforeInput.push(((i.control || i.meta) ? 'Mod+' : '') + (i.shift ? 'Shift+' : '') + i.key); };
  g.on('before-input-event', gbi); win.webContents.on('before-input-event', hbi);
  await bringFront(win);
  out.frontmost = { os: await osFront(), ourPid: process.pid, winFocused: win.isFocused() }; // LINUX
  const d = win.webContents.debugger; if (!d.isAttached()) d.attach('1.3');
  const MOD = { meta: process.platform === 'darwin' ? 4 : 2, shift: 8 }; // LINUX: Ctrl (2) is the shortcut modifier
  const key = async (k, code, vk, mods = 0, text) => { await d.sendCommand('Input.dispatchKeyEvent', { type: text ? 'keyDown' : 'rawKeyDown', key: k, code, windowsVirtualKeyCode: vk, nativeVirtualKeyCode: vk, modifiers: mods, ...(text ? { text } : {}) }); await d.sendCommand('Input.dispatchKeyEvent', { type: 'keyUp', key: k, code, windowsVirtualKeyCode: vk, nativeVirtualKeyCode: vk, modifiers: mods }); await sleep(180); };
  // a) click into the guest input and type (synthetic key events sent to the HOST page's debugger)
  const p = await guestPoint(win, g, '#gi'); await cdpClick(win, p.x, p.y); await sleep(300);
  out.afterClick = { hostActive: await H(win, 'active()'), guestActive: await G(g, 'active()'), guestHasFocus: await G(g, 'document.hasFocus()'), hostHasFocus: await H(win, 'document.hasFocus()'), mainSeesFocused: (webContents.getFocusedWebContents() || {}).id === g.id ? 'guest' : ((webContents.getFocusedWebContents() || {}).id === win.webContents.id ? 'host' : 'other') };
  for (const ch of 'se1') await key(ch, ch === '1' ? 'Digit1' : 'Key' + ch.toUpperCase(), ch.toUpperCase().charCodeAt(0), 0, ch);
  out.guestInputAfterTyping_cdpKeysOnHost = await G(g, `document.getElementById('gi').value`);
  out.hostDomKeydownsDuringGuestTyping = await H(win, 'hostLog.keys.length');
  win.webContents.sendInputEvent({ type: 'keyDown', keyCode: 'e' }); win.webContents.sendInputEvent({ type: 'char', keyCode: 'e' }); win.webContents.sendInputEvent({ type: 'keyUp', keyCode: 'e' }); await sleep(200);
  out.guestInputAfter_sendInputEventOnHost = await G(g, `document.getElementById('gi').value`); out.hostDomKeydownsAfter_sendInputEventOnHost = await H(win, 'hostLog.keys.length');
  g.sendInputEvent({ type: 'keyDown', keyCode: 'f' }); g.sendInputEvent({ type: 'char', keyCode: 'f' }); g.sendInputEvent({ type: 'keyUp', keyCode: 'f' }); await sleep(200);
  out.guestInputAfter_sendInputEventOnGuest = await G(g, `document.getElementById('gi').value`);
  // b) host shortcut Cmd+F while the guest has focus
  const cmdF = async () => {
    const k0 = { host: await H(win, 'hostLog.keys.length'), guest: await G(g, '__keys.length') }; counters.guestBeforeInput.length = 0; counters.hostBeforeInput.length = 0; const m0 = counters.menuFind, h0 = counters.hostShortcutHandled;
    await key('f', 'KeyF', 70, MOD.meta); await sleep(250);
    return { menuAcceleratorFired: counters.menuFind - m0, guestBeforeInput: [...counters.guestBeforeInput], hostBeforeInput: [...counters.hostBeforeInput], hostDomKeydown: (await H(win, 'hostLog.keys.length')) - k0.host, guestDomKeydown: (await G(g, '__keys.length')) - k0.guest, handledInMainViaGuestBeforeInput: counters.hostShortcutHandled - h0, guestStillFocused: await G(g, 'document.hasFocus()'), guestInput: await G(g, `document.getElementById('gi').value`) };
  };
  out.cmdF_observeOnly = await cmdF();
  swallow = true; out.cmdF_mainSwallowsInGuestBeforeInput = await cmdF(); swallow = false;
  // c) Tab / Shift+Tab traversal host -> guest -> host
  await H(win, `document.getElementById('hostBtnA').focus(); true`); await sleep(250);
  const st = async () => `${await H(win, 'active()')}|${(await G(g, 'document.hasFocus()')) ? await G(g, 'active()') : '-'}`;
  out.tab = [await st()];
  for (let i = 0; i < 10; i++) { await key('Tab', 'Tab', 9); out.tab.push(await st()); }
  out.shiftTab = [await st()];
  for (let i = 0; i < 10; i++) { await key('Tab', 'Tab', 9, MOD.shift); out.shiftTab.push(await st()); }
  // d) programmatic focus moves
  await H(win, `document.getElementById('hostInput').focus(); true`); await sleep(200);
  out.hostInputFocused = { hostActive: await H(win, 'active()'), guestHasFocus: await G(g, 'document.hasFocus()') };
  for (const ch of 'h1') await key(ch, ch === '1' ? 'Digit1' : 'KeyH', ch.toUpperCase().charCodeAt(0), 0, ch);
  out.hostInputValue = await H(win, `document.getElementById('hostInput').value`); out.guestInputUnchanged = await G(g, `document.getElementById('gi').value`);
  await H(win, `document.querySelector('webview').focus(); true`); await sleep(300);
  out.webviewFocusCall = { hostActive: await H(win, 'active()'), guestHasFocus: await G(g, 'document.hasFocus()'), guestActive: await G(g, 'active()') };
  for (const ch of 'g2') await key(ch, ch === '2' ? 'Digit2' : 'KeyG', ch.toUpperCase().charCodeAt(0), 0, ch);
  out.afterWebviewFocusTyping = { hostInputValue: await H(win, `document.getElementById('hostInput').value`), guestInput: await G(g, `document.getElementById('gi').value`), guestLastKey: await G(g, '__keys[__keys.length-1]||null') };
  g.removeListener('before-input-event', gbi); win.webContents.removeListener('before-input-event', hbi);
  await G(g, `document.getElementById('gi').value=''; __keys.length=0; true`); await H(win, `document.getElementById('hostInput').value=''; true`);
  return out;
};

checks['8b'] = async (ctx) => { // moving keyboard focus from the guest back to a host field: which ways work?
  const { win, g } = ctx; const out = {};
  await bringFront(win);
  const fr = await osFront(); out.frontmost = (fr.how || '') + ' / ours ' + process.pid; // LINUX: osFront (xdotool) instead of osascript
  const d = win.webContents.debugger; if (!d.isAttached()) d.attach('1.3');
  const type = async (txt) => { for (const ch of txt) { const vk = ch.toUpperCase().charCodeAt(0); await d.sendCommand('Input.dispatchKeyEvent', { type: 'keyDown', key: ch, code: 'Key' + ch.toUpperCase(), windowsVirtualKeyCode: vk, nativeVirtualKeyCode: vk, text: ch }); await d.sendCommand('Input.dispatchKeyEvent', { type: 'keyUp', key: ch, code: 'Key' + ch.toUpperCase(), windowsVirtualKeyCode: vk, nativeVirtualKeyCode: vk }); await sleep(120); } };
  const ways = {
    'host-element-focus-only': async () => { await H(win, `document.getElementById('hostInput').focus(); true`); },
    'webview-blur-then-focus': async () => { await H(win, `document.querySelector('webview').blur(); document.getElementById('hostInput').focus(); true`); },
    'embed-blur-then-focus': async () => { await H(win, `document.querySelector('webview').shadowRoot.querySelector('embed, iframe').blur(); document.getElementById('hostInput').focus(); true`); },
    'main-webContents-focus-then-focus': async () => { win.webContents.focus(); await sleep(100); await H(win, `document.getElementById('hostInput').focus(); true`); },
    'mouse-click-on-host-field': async () => { const r = await H(win, `rect('#hostInput')`); await cdpClick(win, Math.round(r.x + r.w / 2), Math.round(r.y + r.h / 2)); },
    'tab-key-out-not-applicable': null
  };
  for (const [name, fn] of Object.entries(ways)) {
    if (!fn) continue;
    await H(win, `document.getElementById('hostInput').value=''; document.activeElement && document.activeElement.blur(); true`); await G(g, `document.getElementById('gi').value=''; true`);
    const p = await guestPoint(win, g, '#gi'); await cdpClick(win, p.x, p.y); await sleep(300);
    const before = { guestFocus: await G(g, 'document.hasFocus()'), guestActive: await G(g, 'active()') };
    await fn(); await sleep(300);
    await type('ab');
    out[name] = { before, hostActive: await H(win, 'active()'), guestStillHasFocus: await G(g, 'document.hasFocus()'), hostFieldGot: await H(win, `document.getElementById('hostInput').value`), guestFieldGot: await G(g, `document.getElementById('gi').value`), worked: (await H(win, `document.getElementById('hostInput').value`)) === 'ab' };
  }
  await H(win, `document.getElementById('hostInput').value=''; true`); await G(g, `document.getElementById('gi').value=''; true`);
  return out;
};
checks['9'] = async (ctx) => {
  const { win } = ctx; let g = ctx.g; const out = {};
  const painted = async (name) => { await sleep(400); const img = await shot(win, `${TAG}-c9-${name}`); const m = bmp(img); return { leftStripe: cls(px(m, 3, 300)), px: px(m, 3, 300) }; };
  const attachCount = { n: 0 }; const onA = () => attachCount.n++; win.webContents.on('did-attach-webview', onA);
  async function trial(name, hideJs, showJs) {
    const o = {}; let loads = 0; const onL = () => loads++; g.on('did-start-loading', onL);
    await G(g, `window.__state='kept-${name}'; document.getElementById('gi').value='typed-${name}'; document.getElementById('scroller').scrollTop=150; true`);
    const id = g.id; const a0 = attachCount.n; const ev0 = await H(win, 'hostLog.wvEvents.length');
    await H(win, `(()=>{${hideJs};return true})()`);
    await waitFor(() => g.isDestroyed(), 1200);
    o.guestDestroyedWhileHidden = g.isDestroyed();
    if (!g.isDestroyed()) { const s0 = await G(g, 'stat()'); await sleep(600); const s1 = await G(g, 'stat()'); o.whileHidden = { rAFframesIn600ms: s1.frames - s0.frames, timerTicksIn600ms: s1.ticks - s0.ticks, visibilityState: s1.vis, state: await G(g, 'window.__state') }; }
    o.hiddenShot = await painted(name + '-hidden');
    await H(win, `(()=>{${showJs};return true})()`);
    await sleep(800);
    o.wvEvents = (await H(win, 'hostLog.wvEvents')).slice(ev0); o.newAttachEvents = attachCount.n - a0;
    const cur = webContents.getAllWebContents().filter((w) => w.getType() === 'webview');
    o.webviewGuestsNow = cur.map((w) => w.id); o.sameGuestId = cur.some((w) => w.id === id);
    if (g.isDestroyed()) { g = cur[cur.length - 1] || null; if (g) await waitFor(async () => !g.isLoading() && (await G(g, 'document.readyState')) === 'complete', 5000); }
    if (g) { o.after = { state: await G(g, 'window.__state||null'), inputValue: await G(g, `document.getElementById('gi').value`), scrollTop: await G(g, `document.getElementById('scroller').scrollTop`), reloadsDuringTrial: loads, visibilityState: await G(g, 'document.visibilityState') }; const s0 = await G(g, 'stat()'); await sleep(400); const s1 = await G(g, 'stat()'); o.after.rAFframesIn400ms = s1.frames - s0.frames; }
    o.shownShot = await painted(name + '-shown');
    if (g) g.removeListener('did-start-loading', onL);
    if (!g || o.shownShot.leftStripe !== 'magenta') { o.recreated = true; g = await newWebview(win, GUEST); }
    return o;
  }
  out.displayNoneOnWebview = await trial('dn', `document.querySelector('webview').style.display='none'`, `document.querySelector('webview').style.display='flex'`);
  save();
  out.displayNoneOnAncestor = await trial('dna', `document.querySelector('#panel').style.display='none'`, `document.querySelector('#panel').style.display=''`);
  save();
  out.visibilityHidden = await trial('vh', `document.querySelector('webview').style.visibility='hidden'`, `document.querySelector('webview').style.visibility=''`);
  out.offscreen = await trial('off', `const p=document.querySelector('#panel');p.style.position='absolute';p.style.left='-5000px';p.style.height='820px'`, `const p=document.querySelector('#panel');p.style.position='relative';p.style.left='';p.style.height=''`);
  out.zeroSize = await trial('zero', `document.querySelector('#panel').style.width='0px'`, `document.querySelector('#panel').style.width='700px'`);
  out.detachReattachDom = await trial('dom', `window.__keep=document.querySelector('webview');window.__keep.remove()`, `document.querySelector('#scaler').appendChild(window.__keep)`);
  win.webContents.removeListener('did-attach-webview', onA);
  ctx.g = g && !g.isDestroyed() ? g : await newWebview(win, GUEST);
  return out;
};

checks['10'] = async (ctx) => {
  const out = {};
  for (const k of Object.keys(CSPS)) {
    const w = makeWindow(k, { x: 260, y: 200, width: 900, height: 600 });
    const r = { csp: CSPS[k] };
    try {
      await w.loadFile(hostFile(k));
      r.hostScriptRan = (await H(w, 'typeof mk')) === 'function';
      const e0 = R.events.length;
      const g = r.hostScriptRan ? await newWebview(w, GUEST, {}, 4000) : null;
      r.guestCreated = !!g; await sleep(700);
      r.guestLoaded = g ? await G(g, 'document.title').catch(() => null) : null;
      const img = await shot(w, `${TAG}-c10-${k.replace(/[^a-z0-9]/gi, '_')}`); const m = bmp(img);
      r.pixelWhereGuestShouldBe = px(m, 3, 300); r.guestVisible = cls(px(m, 3, 300)) === 'magenta';
      r.embed = r.hostScriptRan ? await H(w, `(()=>{const wv=document.querySelector('webview');const e=wv&&wv.shadowRoot.querySelector('embed');return e?{type:e.getAttribute('type'),w:e.offsetWidth,h:e.offsetHeight}:null})()`) : null;
      r.console = R.events.slice(e0).filter((e) => e.t === 'host-console').map((e) => e.m);
    } catch (e) { r.err = String(e.message || e); }
    out[k] = r; w.destroy(); await sleep(200);
  }
  return out;
};

checks['11'] = async (ctx) => {
  const { win, g } = ctx; const out = {};
  await bringFront(win);
  const script = `tell application "System Events"
tell (first process whose unix id is ${process.pid})
set out to ""
set els to entire contents of window "SE probe erfana"
repeat with e in els
set r to ""
try
set r to r & (role of e as string)
end try
try
set r to r & "|" & (name of e as string)
end try
try
set r to r & "|" & (value of e as string)
end try
try
set r to r & "|" & (description of e as string)
end try
set out to out & r & linefeed
end repeat
return out
end tell
end tell`;
  const q = async (label) => {
    const t0 = Date.now(); const r = await run('python3', ['-I', path.join(__dirname, 'atspi-dump.py'), String(process.pid)], { timeout: 120000 }); // LINUX: AT-SPI tree of this process
    const lines = (r.stdout || '').split('\n').map((l) => l.trim()).filter(Boolean);
    fs.writeFileSync(path.join(OUT, `${TAG}-ax-${label}.txt`), (r.stdout || '') + '\n--stderr--\n' + (r.stderr || '') + (r.err || ''));
    return { ms: Date.now() - t0, err: r.err ? (r.stderr || r.err).trim().slice(0, 300) : null, elements: lines.length, hostItems: lines.filter((l) => /Host A|Host B|host toolbar|side panel/.test(l)).slice(0, 8), guestItems: lines.filter((l) => /SEPROBE|Scrolling paragraph|guest input|Alpha/.test(l)).slice(0, 12), guestItemCount: lines.filter((l) => /SEPROBE|Scrolling paragraph|guest input|Alpha/.test(l)).length, roles: [...new Set(lines.map((l) => l.split('|')[0]))].slice(0, 30) };
  };
  out.accessibilitySupportEnabledBefore = app.accessibilitySupportEnabled;
  out.query1 = await q('1');
  out.accessibilitySupportEnabledAfterQuery1 = app.accessibilitySupportEnabled;
  app.setAccessibilitySupportEnabled(true); await sleep(1500);
  out.query2_afterForceEnable = await q('2');
  // Chromium's own tree for the host page (not the macOS tree)
  try {
    const d = win.webContents.debugger; if (!d.isAttached()) d.attach('1.3');
    const t = await d.sendCommand('Accessibility.getFullAXTree'); const names = t.nodes.map((n) => `${n.role && n.role.value}:${n.name && n.name.value || ''}`);
    out.cdpHostAXTree = { nodes: t.nodes.length, guestNamed: names.filter((n) => /SEPROBE|Scrolling paragraph/.test(n)).length, embedLike: names.filter((n) => /embed|plugin|Embedded|web ?view|iframe/i.test(n)).slice(0, 6), roles: [...new Set(t.nodes.map((n) => n.role && n.role.value))] };
    const gd = g.debugger; gd.attach('1.3'); const t2 = await gd.sendCommand('Accessibility.getFullAXTree'); gd.detach();
    out.cdpGuestAXTree = { nodes: t2.nodes.length, guestNamed: t2.nodes.filter((n) => /SEPROBE|Scrolling paragraph/.test(n.name && n.name.value || '')).length };
  } catch (e) { out.cdpErr = e.message; }
  return out;
};

checks['AXP'] = async (ctx) => { // chrome://accessibility – the in-process dump of the tree handed to macOS
  const { win, g } = ctx; const out = {};
  app.setAccessibilitySupportEnabled(true); await sleep(1000);
  const w = new BrowserWindow({ x: 300, y: 200, width: 1000, height: 700, show: true, title: 'ax' });
  await w.loadURL('chrome://accessibility'); await sleep(1500);
  const X = (js) => w.webContents.executeJavaScript(js, true);
  fs.writeFileSync(path.join(OUT, `${TAG}-axpage.html`), await X('document.documentElement.outerHTML'));
  out.rows = await X(`[...document.querySelectorAll('#pages .row, #pages > div')].map(r=>r.innerText.replace(/\\s+/g,' ').slice(0,160))`);
  for (const mode of ['native', 'internal']) {
    await X(`(()=>{const c=document.querySelector('#internal');if(c&&c.checked!==${mode === 'internal'})c.click();return c?c.checked:null})()`); await sleep(300);
    const clicked = await X(`(()=>{const rows=[...document.querySelectorAll('#pages .row, #pages > div')];const r=rows.find(r=>/SE probe erfana|SE probe host|host-erfana/.test(r.innerText));if(!r)return 'no-row';const b=[...r.querySelectorAll('button,a')].find(b=>/tree/i.test(b.innerText));if(!b)return 'no-button:'+r.innerText.slice(0,200);b.click();return 'clicked:'+b.innerText})()`);
    await sleep(2500);
    const txt = await X(`(()=>{const rows=[...document.querySelectorAll('#pages .row, #pages > div')];const r=rows.find(r=>/SE probe erfana|SE probe host|host-erfana/.test(r.innerText));const p=r&&r.querySelector('pre, .tree, [id^=tree]');return p?p.innerText:(r?r.innerText:'')})()`);
    fs.writeFileSync(path.join(OUT, `${TAG}-axtree-${mode}.txt`), txt);
    const lines = txt.split('\n');
    out[mode] = { clicked, lines: lines.length, hostLines: lines.filter((l) => /Host A|Host B|side panel/.test(l)).length, guestLines: lines.filter((l) => /SEPROBE|Scrolling paragraph/.test(l)).length, sampleGuest: lines.filter((l) => /SEPROBE/.test(l)).slice(0, 6).map((l) => l.trim().slice(0, 200)), aroundEmbed: lines.filter((l) => /embed|plugin|Embedded|AXWebArea|rootWebArea|iframe/i.test(l)).slice(0, 8).map((l) => l.trim().slice(0, 200)) };
  }
  w.destroy();
  return out;
};

checks['13'] = async (ctx) => { // real https site
  const { win } = ctx; const out = {};
  const g = await newWebview(win, 'https://example.com/', {}, 15000);
  out.attached = !!g; if (g) { out.url = g.getURL(); out.title = await G(g, 'document.title').catch((e) => 'ERR ' + e.message); out.h1 = await G(g, `(document.querySelector('h1')||{}).textContent`).catch(() => null); }
  await sleep(500); await shot(win, `${TAG}-c13-https-capturePage`); await oshot(win, `${TAG}-c13-https-screen`);
  await H(win, `overlay(true,'auto')`); await sleep(300); await oshot(win, `${TAG}-c13-https-overlay-screen`); await H(win, `overlay(false)`);
  ctx.g = await newWebview(win, GUEST);
  return out;
};

checks['S'] = async (ctx) => { // native <select> popup
  const { win, g } = ctx; const out = {};
  await bringFront(win);
  const p = await guestPoint(win, g, '#gs'); const cb = win.getContentBounds(); out.selectHostPoint = p; out.contentBounds = cb;
  const f = path.join(SHOTS, `${TAG}-cS-select-open-screen.png`);
  // independent helper: screenshot the screen region, then press Escape only if we are frontmost
  const esc = `tell application "System Events"\nif unix id of (first process whose frontmost is true) is ${process.pid} then key code 53\nend tell`;
  const helper = spawn('/bin/sh', ['-c', `sleep 1.5; xwd -silent -root -out "${f}.xwd"; convert "xwd:${f}.xwd" "png:${f}"; rm -f "${f}.xwd"; xdotool key Escape; sleep 0.5`], { stdio: 'ignore', env: XENV }); // LINUX
  const helperDone = new Promise((r) => helper.on('exit', r));
  const t0 = Date.now(); await cdpClick(win, p.x, p.y); out.clickReturnedMs = Date.now() - t0;
  await helperDone; out.afterHelperMs = Date.now() - t0;
  out.shot = fs.existsSync(f) ? path.basename(f) : null;
  await sleep(300);
  out.guestSelectValue = await G(g, `document.getElementById('gs').value`);
  // choose with keyboard: focus select, arrow down via OS
  await G(g, `document.getElementById('gs').focus(); true`);
  return out;
};

// ---------- LINUX: extra checks driven by real X input (XTEST), not injected events ----------
checks['3os'] = async (ctx) => { // real pointer: overlay vs page
  const { win, g } = ctx; const out = {};
  await bringFront(win); out.front = await osFront();
  const p = await guestPoint(win, g, '#gb'); const o = origin(win); const sx = o.x + p.x, sy = o.y + p.y; out.screenPoint = [sx, sy]; out.origin = o;
  const snap = async () => ({ guestClicks: (await G(g, '__clicks.length')), guestLast: await G(g, '__clicks[__clicks.length-1]||null'), overlayClicks: await H(win, 'hostLog.overlayClicks'), guestMoves: await G(g, '__moves') });
  const click = () => xdo(['mousemove', sx, sy, 'sleep', '0.2', 'click', '1']);
  await H(win, `overlay(true,'auto')`); await sleep(200);
  let s0 = await snap(); out.sendA = await click(); await sleep(400); let s1 = await snap();
  out.overlayOn = { overlayGotClick: s1.overlayClicks - s0.overlayClicks, guestGotClick: s1.guestClicks - s0.guestClicks, guestMoves: s1.guestMoves - s0.guestMoves };
  await H(win, `overlay(true,'none')`); await sleep(200);
  s0 = await snap(); out.sendB = await click(); await sleep(400); s1 = await snap();
  out.pointerEventsNone = { overlayGotClick: s1.overlayClicks - s0.overlayClicks, guestGotClick: s1.guestClicks - s0.guestClicks, guestTarget: s1.guestClicks > s0.guestClicks ? s1.guestLast : null, expectedGuestPoint: [p.gx, p.gy] };
  await H(win, `overlay(false)`); await sleep(200);
  s0 = await snap(); out.sendC = await click(); await sleep(400); s1 = await snap();
  out.noOverlay = { guestGotClick: s1.guestClicks - s0.guestClicks, guestTarget: s1.guestClicks > s0.guestClicks ? s1.guestLast : null };
  const st0 = await G(g, 'stat()'); out.sendWheel = await xdo(['mousemove', o.x + 300, o.y + 500, 'sleep', '0.2', 'click', '5', 'click', '5', 'click', '5']); await sleep(600);
  const st1 = await G(g, 'stat()'); out.wheel = { guestWheelEvents: st1.wheels - st0.wheels, scrollTopBefore: st0.scrollTop, scrollTopAfter: st1.scrollTop };
  await G(g, `document.getElementById('scroller').scrollTop=0`);
  // click-to-guest-handler latency with a real X click (Date.now on both sides)
  const lat = []; for (let i = 0; i < 10; i++) { const n0 = await G(g, '__clicks.length'); await run('xdotool', ['mousemove', String(sx), String(sy)], { env: XENV }); await sleep(100); const t0 = Date.now(); await run('xdotool', ['click', '1'], { env: XENV }); const ok = await waitFor(async () => (await G(g, '__clicks.length')) > n0, 1000, 5); if (ok) lat.push((await G(g, '__clicks[__clicks.length-1].t')) - t0); }
  lat.sort((a, b) => a - b); out.xClickToGuestHandlerMs = { n: lat.length, p50: lat[Math.floor(lat.length / 2)], max: lat[lat.length - 1], note: 'includes starting the xdotool process' };
  await parkPointer();
  return out;
};

checks['8os'] = async (ctx) => { // real keys: typing, Ctrl+F while the guest has focus, Tab order
  const { win, g } = ctx; const out = {};
  const counters = { menuFind: 0, guestBeforeInput: [], hostBeforeInput: [], swallowed: 0 }; let swallow = false;
  const fmt = (i) => (i.control ? 'Ctrl+' : '') + (i.shift ? 'Shift+' : '') + i.key;
  const gbi = (e, i) => { if (i.type === 'keyDown') { counters.guestBeforeInput.push(fmt(i)); if (swallow && i.control && i.key.toLowerCase() === 'f') { e.preventDefault(); counters.swallowed++; } } };
  const hbi = (e, i) => { if (i.type === 'keyDown') counters.hostBeforeInput.push(fmt(i)); };
  g.on('before-input-event', gbi); win.webContents.on('before-input-event', hbi);
  await bringFront(win); out.front = await osFront(); out.winFocused = win.isFocused();
  const p = await guestPoint(win, g, '#gi'); const o = origin(win);
  if (process.env.PROBE_NO_XPOINTER) { await cdpClick(win, p.x, p.y); out.click = 'cdp (window position unknown)'; } else out.click = await xdo(['mousemove', o.x + p.x, o.y + p.y, 'sleep', '0.2', 'click', '1']);
  await sleep(400);
  out.afterClick = { hostActive: await H(win, 'active()'), guestActive: await G(g, 'active()'), guestHasFocus: await G(g, 'document.hasFocus()'), hostHasFocus: await H(win, 'document.hasFocus()'), mainSeesFocused: (webContents.getFocusedWebContents() || {}).id === g.id ? 'guest' : ((webContents.getFocusedWebContents() || {}).id === win.webContents.id ? 'host' : 'other') };
  const hk0 = await H(win, 'hostLog.keys.length');
  out.type = await xdo(['type', '--delay', '60', 'se1']); await sleep(500);
  out.guestInputValueAfterOsTyping = await G(g, `document.getElementById('gi').value`);
  out.hostDomKeydownsDuringGuestTyping = (await H(win, 'hostLog.keys.length')) - hk0;
  out.beforeInputDuringTyping = { guest: [...counters.guestBeforeInput], host: [...counters.hostBeforeInput] };
  const ctrlF = async () => {
    const k0 = { host: await H(win, 'hostLog.keys.length'), guest: await G(g, '__keys.length') }; counters.guestBeforeInput.length = 0; counters.hostBeforeInput.length = 0; const m0 = counters.menuFind, h0 = counters.swallowed;
    const sent = await xdo(['key', 'ctrl+f']); await sleep(500);
    return { sent, menuAcceleratorFired: counters.menuFind - m0, guestBeforeInput: [...counters.guestBeforeInput], hostBeforeInput: [...counters.hostBeforeInput], hostDomKeydown: (await H(win, 'hostLog.keys.length')) - k0.host, guestDomKeydown: (await G(g, '__keys.length')) - k0.guest, handledInMainViaGuestBeforeInput: counters.swallowed - h0, guestStillFocused: await G(g, 'document.hasFocus()'), guestInput: await G(g, `document.getElementById('gi').value`) };
  };
  out.ctrlF_noMenu = await ctrlF();
  swallow = true; out.ctrlF_mainSwallowsInGuestBeforeInput = await ctrlF(); swallow = false;
  if (!process.env.PROBE_NO_MENU) { Menu.setApplicationMenu(Menu.buildFromTemplate([{ label: 'Probe', submenu: [{ label: 'Find', accelerator: 'CmdOrCtrl+F', click: () => counters.menuFind++ }] }])); await sleep(700); out.ctrlF_withMenuAccelerator = await ctrlF(); Menu.setApplicationMenu(null); await sleep(700); } else out.ctrlF_withMenuAccelerator = 'not run (PROBE_NO_MENU)';
  // Tab order with real keys
  await H(win, `document.getElementById('hostBtnA').focus(); true`); await sleep(300);
  const st = async () => `${await H(win, 'active()')}|${(await G(g, 'document.hasFocus()')) ? await G(g, 'active()') : '-'}`;
  out.tab = [await st()]; const sends = new Set();
  for (let i = 0; i < 10; i++) { sends.add(await xdo(['key', 'Tab'])); await sleep(250); out.tab.push(await st()); }
  out.shiftTab = [await st()];
  for (let i = 0; i < 10; i++) { sends.add(await xdo(['key', 'shift+Tab'])); await sleep(250); out.shiftTab.push(await st()); }
  out.tabSends = [...sends];
  await H(win, `document.getElementById('hostInput').focus(); true`); await sleep(250);
  out.typeHost = await xdo(['type', '--delay', '60', 'h1']); await sleep(400);
  out.hostInputValue = await H(win, `document.getElementById('hostInput').value`); out.guestInputFinal = await G(g, `document.getElementById('gi').value`);
  await H(win, `document.querySelector('webview').focus(); true`); await sleep(300);
  out.typeAfterWebviewFocus = await xdo(['type', '--delay', '60', 'g2']); await sleep(400);
  out.afterWebviewFocusTyping = { hostInputValue: await H(win, `document.getElementById('hostInput').value`), guestInput: await G(g, `document.getElementById('gi').value`), guestActive: await G(g, 'active()') };
  g.removeListener('before-input-event', gbi); win.webContents.removeListener('before-input-event', hbi);
  await G(g, `document.getElementById('gi').value=''; __keys.length=0; true`); await H(win, `document.getElementById('hostInput').value=''; true`);
  await parkPointer();
  return out;
};

checks['8f'] = async (ctx) => { // LINUX: who gets the keys when the host moves focus to its own field while the guest has focus
  const { win, g } = ctx; const out = {};
  await bringFront(win); const o = origin(win);
  const xclick = (x, y) => xdo(['mousemove', o.x + Math.round(x), o.y + Math.round(y), 'sleep', '0.2', 'click', '1']);
  const intoGuest = async () => { const p = await guestPoint(win, g, '#gi'); await xclick(p.x, p.y); await sleep(350); await G(g, `document.getElementById('gi').value=''; true`); await H(win, `document.getElementById('hostInput').value=''; true`); };
  const typeAndRead = async (txt) => { const sent = await xdo(['type', '--delay', '60', txt]); await sleep(450); return { sent, hostInput: await H(win, `document.getElementById('hostInput').value`), guestInput: await G(g, `document.getElementById('gi').value`), hostActive: await H(win, 'active()'), guestHasFocus: await G(g, 'document.hasFocus()'), mainSeesFocused: (webContents.getFocusedWebContents() || {}).id === g.id ? 'guest' : ((webContents.getFocusedWebContents() || {}).id === win.webContents.id ? 'host' : 'other') }; };
  const trial = async (name, moveJs, mainFn) => { await intoGuest(); if (mainFn) await mainFn(); if (moveJs) await H(win, `(()=>{${moveJs};return true})()`); await sleep(300); out[name] = await typeAndRead('ab'); };
  // a) real mouse click on the host field
  await intoGuest(); const hr = await H(win, `rect('#hostInput')`); await xclick(hr.x + hr.w / 2, hr.y + hr.h / 2); await sleep(300); out.realClickOnHostField = await typeAndRead('ab');
  // b) host script calls focus() on its own field
  await trial('hostElementFocus', `document.getElementById('hostInput').focus()`);
  // c) candidate workarounds
  await trial('webviewBlurThenFocus', `document.querySelector('webview').blur();document.getElementById('hostInput').focus()`);
  await trial('windowFocusThenFocus', `window.focus();document.getElementById('hostInput').focus()`);
  await trial('mainWebContentsFocusThenFocus', `document.getElementById('hostInput').focus()`, async () => { win.webContents.focus(); await sleep(150); });
  await trial('focusThenMainWebContentsFocus', null, async () => { await H(win, `document.getElementById('hostInput').focus(); true`); await sleep(100); win.webContents.focus(); await sleep(150); });
  await trial('embedBlurThenFocus', `document.querySelector('webview').shadowRoot.querySelector('embed').blur();document.getElementById('hostInput').focus()`);
  await trial('inertToggleThenFocus', `const w=document.querySelector('webview');w.inert=true;document.getElementById('hostInput').focus();setTimeout(()=>{w.inert=false},100)`);
  await trial('visibilityHiddenBlinkThenFocus', `const w=document.querySelector('webview');w.style.visibility='hidden';document.getElementById('hostInput').focus();setTimeout(()=>{w.style.visibility=''},100)`);
  await trial('guestWindowBlurThenFocus', `document.getElementById('hostInput').focus()`, async () => { await G(g, 'window.blur(); document.activeElement && document.activeElement.blur(); true'); await sleep(100); });
  await trial('osWindowBlurFocusThenFocus', `document.getElementById('hostInput').focus()`, async () => { win.blur(); await sleep(200); win.focus(); await sleep(300); });
  await trial('focusThenMainFocusOnHostFrame', null, async () => { await H(win, `document.getElementById('hostInput').focus(); true`); try { win.webContents.mainFrame.executeJavaScript('window.focus()', true); } catch {} win.focusOnWebView && win.focusOnWebView(); await sleep(200); });
  await trial('mainSendInputEventClickOnHostField', null, async () => { sieClick(win, Math.round(hr.x + hr.w / 2), Math.round(hr.y + hr.h / 2)); await sleep(200); });
  await trial('mainSendInputEventClickOnEmptyHostAreaThenFocus', `document.getElementById('hostInput').focus()`, async () => { sieClick(win, 1000, 20); await sleep(200); });
  await trial('displayNoneBlinkThenFocus', `const w=document.querySelector('webview');w.style.display='none';document.getElementById('hostInput').focus();setTimeout(()=>{w.style.display='flex'},100)`);
  // d) and back: host field focused (by real click), then webview.focus()
  await xclick(hr.x + hr.w / 2, hr.y + hr.h / 2); await sleep(300); await H(win, `document.getElementById('hostInput').value=''; true`); await G(g, `document.getElementById('gi').value=''; document.getElementById('gi').focus(); true`);
  await H(win, `document.querySelector('webview').focus(); true`); await sleep(300); out.webviewFocusFromHostField = await typeAndRead('ab');
  await G(g, `document.getElementById('gi').value=''; true`); await H(win, `document.getElementById('hostInput').value=''; true`); await parkPointer();
  return out;
};

checks['12'] = async (ctx) => { // IME: synthetic composition only (debugging protocol), no real input method
  const { win, g } = ctx; const out = { note: 'synthetic composition via CDP Input.imeSetComposition; no real input method (ibus/fcitx) involved' };
  const prep = () => G(g, `(()=>{const i=document.getElementById('gi');i.value='';if(!window.__ime){window.__ime=[];for(const t of ['compositionstart','compositionupdate','compositionend'])i.addEventListener(t,e=>__ime.push(t+':'+(e.data||'')));}__ime.length=0;return true})()`);
  const compose = async (d) => { await d.sendCommand('Input.imeSetComposition', { text: 'に', selectionStart: 1, selectionEnd: 1 }); await sleep(150); await d.sendCommand('Input.imeSetComposition', { text: 'にほん', selectionStart: 3, selectionEnd: 3 }); await sleep(150); await d.sendCommand('Input.insertText', { text: '日本' }); await sleep(250); };
  const read = async () => ({ events: await G(g, '__ime.slice()'), value: await G(g, `document.getElementById('gi').value`) });
  await prep(); const p = await guestPoint(win, g, '#gi'); await cdpClick(win, p.x, p.y); await sleep(300);
  out.guestFocused = await G(g, `document.hasFocus() && active()`);
  const d = win.webContents.debugger; if (!d.isAttached()) d.attach('1.3');
  try { await compose(d); } catch (e) { out.hostErr = e.message; }
  out.viaHostPage = await read();
  await prep();
  try { const gd = g.debugger; gd.attach('1.3'); await compose(gd); gd.detach(); } catch (e) { out.guestErr = e.message; }
  out.viaGuestPage = await read();
  await G(g, `document.getElementById('gi').value=''; true`);
  return out;
};

// =====================================================================
(async () => {
  await app.whenReady();
  if (process.platform === 'linux') Menu.setApplicationMenu(null); // LINUX: no menu bar, so the page area is exactly the window (as on macOS)
  R.linux = { wayland: WAYLAND, ozone: app.commandLine.getSwitchValue('ozone-platform'), DISPLAY: process.env.DISPLAY || null, WAYLAND_DISPLAY: process.env.WAYLAND_DISPLAY || null, gpuFeatureStatus: app.getGPUFeatureStatus(), noSandbox: app.commandLine.hasSwitch('no-sandbox') };
  app.getGPUInfo('basic').then((i) => { R.linux.gpuBasic = { gpuDevice: i.gpuDevice, aux: i.auxAttributes && { glRenderer: i.auxAttributes.glRenderer, glImplementationParts: i.auxAttributes.glImplementationParts, softwareRendering: i.auxAttributes.softwareRendering } }; }).catch((e) => { R.linux.gpuErr = String(e); });
  setTimeout(() => { R.watchdog = 'timeout'; save(); app.exit(3); }, +arg('watchdog', '420000'));
  await new Promise((r) => server.listen(0, '127.0.0.1', r)); PORT = server.address().port; GUEST = `http://127.0.0.1:${PORT}/page.html`;
  PROFILE_DIR = arg('profile-outside') ? path.join(TMP, 'project-profile') : path.join(app.getPath('sessionData'), 'browser-profiles', 'project-a', 'chromium'); fs.mkdirSync(PROFILE_DIR, { recursive: true }); R.profileDir = PROFILE_DIR; R.sessionData = app.getPath('sessionData');
  projectSession = session.fromPath(PROFILE_DIR);
  R.featureFlags = { enable: app.commandLine.getSwitchValue('enable-features'), disable: app.commandLine.getSwitchValue('disable-features') };
  const win = makeWindow(arg('csp', 'erfana'));
  await win.loadFile(hostFile(arg('csp', 'erfana')));
  const ctx = { win, g: null };
  R.linux.hostViewport = await H(win, '({w:innerWidth,h:innerHeight,dpr:devicePixelRatio})'); R.linux.contentBounds = win.getContentBounds(); R.linux.fullscreen = win.isFullScreen(); // LINUX
  ctx.g = await newWebview(win, GUEST);
  R.initialWebview = { attached: !!ctx.g, gate: gateLog.slice() };
  log('initial webview', !!ctx.g); save();
  await sleep(500);
  for (const c of CHECKS) {
    if (!checks[c]) continue;
    log('check', c, 'start'); const t0 = Date.now();
    try { if (!ctx.g && c !== '10') throw new Error('no guest webview'); R.checks[c] = await checks[c](ctx); } catch (e) { R.checks[c] = { ERROR: String(e && e.stack || e).slice(0, 1200) }; }
    R.checks[c + '-ms'] = Date.now() - t0; log('check', c, 'done', Date.now() - t0, 'ms'); save();
    if (!ctx.g || ctx.g.isDestroyed()) { try { ctx.g = await newWebview(win, GUEST); } catch {} }
  }
  R.finished = new Date().toISOString(); R.gateLogCount = gateLog.length; save();
  log('done'); server.close(); app.exit(0);
})().catch((e) => { R.fatal = String(e && e.stack || e); save(); app.exit(2); });
