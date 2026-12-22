// A0 early measurements – probe app. Plain Electron main process, no Erfana code.
// Run: electron . --out=<dir> [--m=1,2,3,4,5] [--screen=xvfb|real] [--build-info=<BUILD-INFO json>]
// OS-specific parts (real key input, screenshots, window list) live in PLATFORM below; an OS without an
// entry there reports those steps as "not supported" and still runs the rest.
const { app, BrowserWindow, webContents } = require('electron');
const path = require('path'), fs = require('fs'), os = require('os'), http = require('http');
const { execFile } = require('child_process');

const arg = (n, d) => { const a = process.argv.find((x) => x.startsWith('--' + n + '=')); return a ? a.slice(n.length + 3) : d; };
const OUT = path.resolve(arg('out', path.join(os.tmpdir(), 'a0-out')));
const ONLY = arg('m', '1,2,3,4,5').split(',');
const SCREEN = arg('screen', 'xvfb');
fs.mkdirSync(OUT, { recursive: true });
app.setPath('userData', fs.mkdtempSync(path.join(os.tmpdir(), 'a0-userdata-')));

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const run = (cmd, args) => new Promise((res) => execFile(cmd, args.map(String), { timeout: 20000 }, (err, stdout, stderr) => res({ err: err ? String(err.message).slice(0, 300) : null, stdout: String(stdout), stderr: String(stderr) })));
async function waitFor(fn, timeout = 8000, step = 20) { const t0 = Date.now(); for (;;) { let v; try { v = await fn(); } catch { v = false; } if (v) return v; if (Date.now() - t0 > timeout) return null; await sleep(step); } }
const raw = {};
const logRec = (m, rec) => { (raw[m] ||= []).push(rec); fs.appendFileSync(path.join(OUT, `m${m}.jsonl`), JSON.stringify(rec) + '\n'); console.log(`[a0 m${m}]`, JSON.stringify(rec).slice(0, 400)); };

// ---------- platform layer ----------
const xid = (win) => win.getNativeWindowHandle().readUInt32LE(0);
const PLATFORM = {
  linux: {
    // real X input through XTEST; needs an X11 window (--ozone-platform=x11) and an active window manager
    available: async () => !(await run('xdotool', ['version'])).err,
    activate: (win) => run('xdotool', ['windowactivate', '--sync', xid(win)]),
    keys: (text) => run('xdotool', ['type', '--delay', '40', text]),
    key: (k) => run('xdotool', ['key', k]),
    click: async (x, y) => { await run('xdotool', ['mousemove', '--sync', x, y]); await run('xdotool', ['click', '1']); return run('xdotool', ['mousemove', '1590', '990']); },
    screenshot: (file) => run('import', ['-window', 'root', '-resize', '50%', file]),
    windows: async () => { const r = await run('xwininfo', ['-root', '-children']); return (r.stdout.match(/^\s+0x[0-9a-f]+ .*$/gm) || []).map((l) => l.trim()).filter((l) => !/has no name/.test(l)); },
    tool: 'xdotool', toolVersion: async () => (await run('xdotool', ['version'])).stdout.trim(), unavailable: 'xdotool missing'
  },
  // real input through SendInput, in win/a0-input.ps1 (one PowerShell process for the whole run, no admin).
  // Needs an unlocked interactive desktop. Keys and clicks are sent only while the probe owns the foreground window.
  // Coordinates: main.js works in DIP; screen.dipToScreenPoint turns them into the physical pixels SendInput uses.
  win32: (() => {
    let child = null, buf = '';
    const waiting = [];
    const call = (...a) => new Promise((res) => {
      if (!child) {
        child = require('child_process').spawn('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', path.join(__dirname, 'win', 'a0-input.ps1'), String(process.pid)], { stdio: ['pipe', 'pipe', 'pipe'], windowsHide: true });
        child.stdout.on('data', (d) => { buf += d; let i; while ((i = buf.indexOf('\n')) >= 0) { const l = buf.slice(0, i).trim(); buf = buf.slice(i + 1); const w = waiting.shift(); if (w) { let v; try { v = JSON.parse(l); } catch { v = { err: 'bad reply ' + l.slice(0, 200) }; } w(v); } } });
        child.stderr.on('data', (d) => console.log('[a0 win-input stderr]', String(d).slice(0, 400)));
        child.on('exit', (c) => { child = null; while (waiting.length) waiting.shift()({ err: 'input helper exited ' + c }); });
      }
      waiting.push(res); child.stdin.write(a.map(String).join('\t') + '\n');
    });
    const scr = () => require('electron').screen;
    const away = () => { const b = scr().getPrimaryDisplay().bounds; return scr().dipToScreenPoint({ x: b.x + b.width - 10, y: b.y + b.height - 10 }); };
    let ok = null;
    return {
      available: async () => { if (ok === null) { const r = await call('ping'); ok = !r.err && r.inputDesktop === true; } return ok; },
      activate: (w) => call('activate', w.getNativeWindowHandle().readBigUInt64LE(0)),
      keys: (text) => call('keys', text, 40),
      key: (k) => call('key', k),
      click: (x, y) => { const p = scr().dipToScreenPoint({ x, y }), a = away(); return call('click', p.x, p.y, a.x, a.y); },
      // the probe window's rectangle only (a native dialog over it is inside it), never the whole desktop
      screenshot: (file) => call('shot', file, win.getNativeWindowHandle().readBigUInt64LE(0)),
      windows: async () => { const r = await call('windows'); return r.err ? [r.err] : r.windows; }
    };
  })(),
  darwin: (() => {
    // Real input through System Events (osascript). It needs the Accessibility permission for the process that
    // started the probe. available() asks AXIsProcessTrusted(), which never prompts; without the permission the
    // probe sends no System Events input at all (no prompt, no settings change) and reports the rows as not measured.
    let trusted;
    const jxa = (code) => run('osascript', ['-l', 'JavaScript', '-e', code]);
    const se = (line) => run('osascript', ['-e', `tell application "System Events" to ${line}`]);
    const KEYCODE = { Return: 36, Escape: 53 };
    const P = {
      available: async () => { if (trusted === undefined) trusted = (await jxa('ObjC.import("ApplicationServices"); $.AXIsProcessTrusted()')).stdout.trim() === 'true'; return trusted; },
      activate: async () => { app.focus({ steal: true }); if (win) win.focus(); await sleep(150); return {}; },
      keys: async (text) => ((await P.available()) ? se(`keystroke ${JSON.stringify(text)}`) : { err: P.unavailable }),
      key: async (k) => ((await P.available()) ? (KEYCODE[k] ? se(`key code ${KEYCODE[k]}`) : se(`keystroke ${JSON.stringify(k)}`)) : { err: P.unavailable }),
      click: async (x, y) => ((await P.available()) ? se(`click at {${x}, ${y}}`) : { err: P.unavailable }),
      // the probe window's rectangle only (no other app on the screen), no sound; scaled down so the png stays small
      screenshot: async (file) => { const b = win.getBounds(); const r = await run('screencapture', ['-x', '-t', 'png', '-R', `${b.x},${b.y},${b.width},${b.height}`, file]); if (!r.err) await run('sips', ['-Z', '1400', file]); return r; },
      windows: async () => {
        const r = await jxa('ObjC.import("CoreGraphics"); var a=ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1|16,0)); var o=[]; for (var i=0;i<a.count;i++){var d=a.objectAtIndex(i); var b=ObjC.deepUnwrap(d.objectForKey("kCGWindowBounds")); o.push([ObjC.unwrap(d.objectForKey("kCGWindowOwnerName")), ObjC.unwrap(d.objectForKey("kCGWindowName")), ObjC.unwrap(d.objectForKey("kCGWindowLayer")), b.Width+"x"+b.Height+"@"+b.X+","+b.Y].join("|"))}; o.join("\\n")');
        return r.err ? [r.err] : r.stdout.split('\n').filter((l) => /^(Electron|A0)/.test(l));
      },
      tool: 'osascript', toolVersion: async () => `System Events; Accessibility trusted: ${await P.available()}`,
      unavailable: 'not measured – needs Accessibility permission'
    };
    return P;
  })()
};
const P = PLATFORM[process.platform] || null;
const notSupported = { err: `not supported on ${process.platform}` };

// ---------- guest page ----------
const GUEST_HTML = `<!doctype html><html><head><meta charset="utf-8"><title>A0 guest</title></head>
<body style="background:#f4f4f4;font:14px sans-serif"><p>count <span id="cnt">0</span></p><input id="gi" placeholder="guest input">
<script>
window.__count=0;setInterval(()=>{__count++;cnt.textContent=__count},100);
window.__mark=null;window.__keys=[];
addEventListener('keydown',e=>__keys.push(e.key),true);
window.st=()=>({count:__count,mark:__mark,val:gi.value,active:document.activeElement?(document.activeElement.id||document.activeElement.tagName):null,hasFocus:document.hasFocus(),keys:__keys.length});
</script></body></html>`;
let PORT = 0;
const server = http.createServer((req, res) => { res.writeHead(200, { 'content-type': 'text/html', 'cache-control': 'no-store' }); res.end(GUEST_HTML); });
const guestUrl = (q) => `http://127.0.0.1:${PORT}/g?${q}`;

// ---------- host window ----------
let win;
const attaches = []; // every did-attach-webview on the host
const H = (js) => win.webContents.executeJavaScript(js, true);
const G = (g, js) => g.executeJavaScript(js, true);
function makeWindow() {
  win = new BrowserWindow({ x: 40, y: 40, width: 1300, height: 720, useContentSize: true, show: true, title: 'A0 probe',
    webPreferences: { sandbox: true, contextIsolation: true, nodeIntegration: false, webviewTag: true } });
  win.webContents.on('will-attach-webview', (e, prefs) => { delete prefs.preload; prefs.sandbox = true; prefs.contextIsolation = true; prefs.nodeIntegration = false; });
  win.webContents.on('did-attach-webview', (e, g) => {
    const rec = { t: Date.now(), guestId: g.id, token: null };
    try { rec.token = typeof g._getSurfaceEmbedToken === 'function' ? g._getSurfaceEmbedToken() : 'no-method'; } catch (err) { rec.token = 'ERR ' + err.message; }
    attaches.push(rec);
    // runs in the host renderer after the event reached main; the timeline entry says so in its name
    H(`mark('main-did-attach-webview(exec-after)')`).catch(() => {});
  });
  return win.loadFile(path.join(__dirname, 'host.html'));
}
async function newWebview(q) {
  const before = attaches.length;
  await H(`mk(${JSON.stringify(guestUrl(q))})`);
  const a = await waitFor(() => attaches.length > before && attaches[attaches.length - 1], 8000);
  if (!a) return null;
  const g = webContents.fromId(a.guestId);
  await waitFor(async () => !g.isDestroyed() && !g.isLoading() && (await G(g, 'document.readyState')) === 'complete', 8000);
  return g;
}
// Focus the guest input the way a user does: a real click on it where the platform can (P.click),
// else the webview element's focus() plus gi.focus(). Returns how focus was reached and the guest's hasFocus.
async function focusGuestInput(g) {
  win.focus(); if (P) await P.activate(win);
  await G(g, `gi.value='';true`);
  let how = 'element-focus';
  if (P && (await P.available()) && process.env.A0_FOCUS !== 'element') {
    const cb = win.getContentBounds(); const wr = await H(`(()=>{const r=$('webview').getBoundingClientRect();return{x:r.x,y:r.y}})()`);
    const gr = await G(g, `(()=>{const r=gi.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2}})()`);
    const cx = Math.round(cb.x + wr.x + gr.x), cy = Math.round(cb.y + wr.y + gr.y);
    await P.click(cx, cy); how = 'real-click';
    // macOS: the first click on a window that is not frontmost only activates it; click once more if focus did not arrive
    await sleep(200); if (!(await G(g, 'st()')).hasFocus) { await P.click(cx, cy); how = 'real-click-x2'; }
  } else { await H(`$('webview').focus();true`); g.focus(); await G(g, `gi.focus();true`); }
  await sleep(200);
  const st = await G(g, 'st()');
  return { how, guestHasFocus: st.hasFocus, guestActive: st.active };
}

// ---------- measurements ----------
const M = {};

// 1. O-3: is the Surface Embed <embed> in webview.shadowRoot at creation, at did-start-loading, at main's did-attach-webview?
M[1] = async () => {
  const runs = 20, rows = [];
  for (let i = 0; i < runs; i++) {
    const g = await newWebview('m1=' + i);
    await sleep(300);
    const T = await H('T');
    const pick = (at) => { const e = T.find((x) => x.at === at); return e ? { t: +e.t.toFixed(2), sr: e.sr, embed: e.embed, kids: e.kids, contentId: e.contentId } : null; };
    const firstEmbed = T.find((x) => x.embed);
    const a = attaches[attaches.length - 1];
    const rec = { run: i, guestLoaded: !!g, timeline: T.map((e) => ({ at: e.at, t: +e.t.toFixed(2), sr: e.sr, embed: e.embed, kids: e.kids, contentId: e.contentId })),
      atCreate: pick('createElement'), atAppend: pick('appendChild'), atDidStartLoading: pick('did-start-loading(dom)'), atMainAttach: pick('main-did-attach-webview(exec-after)'),
      firstEmbedAt: firstEmbed ? firstEmbed.at : null, mainToken: a ? a.token : null };
    rec.tokenMatchesEmbed = !!rec.atMainAttach && rec.atMainAttach.contentId === rec.mainToken;
    logRec(1, rec); rows.push(rec);
  }
  const count = (f) => rows.filter(f).length;
  return { runs, embedAtCreate: count((r) => r.atCreate && r.atCreate.embed), embedAtAppend: count((r) => r.atAppend && r.atAppend.embed),
    didStartLoadingSeen: count((r) => r.atDidStartLoading), embedAtDidStartLoading: count((r) => r.atDidStartLoading && r.atDidStartLoading.embed),
    embedAtMainAttach: count((r) => r.atMainAttach && r.atMainAttach.embed), tokenMatchesEmbed: count((r) => r.tokenMatchesEmbed),
    firstEmbedAt: [...new Set(rows.map((r) => r.firstEmbedAt))],
    // the <embed> exists before it is wired to a guest: its data-content-id is the Surface Embed token
    contentIdAtCreate: count((r) => r.atCreate && r.atCreate.contentId), contentIdAtAppend: count((r) => r.atAppend && r.atAppend.contentId),
    contentIdAtDidStartLoading: count((r) => r.atDidStartLoading && r.atDidStartLoading.contentId), contentIdAtMainAttach: count((r) => r.atMainAttach && r.atMainAttach.contentId),
    firstContentIdAt: [...new Set(rows.map((r) => { const e = r.timeline.find((x) => x.contentId); return e ? e.at : null; }))],
    msAppendToContentId: rows.map((r) => { const e = r.timeline.find((x) => x.contentId); return e && r.atAppend ? +(e.t - r.atAppend.t).toFixed(1) : null; }),
    msContentIdToDidStartLoading: rows.map((r) => { const e = r.timeline.find((x) => x.contentId); return e && r.atDidStartLoading ? +(r.atDidStartLoading.t - e.t).toFixed(1) : null; }) };
};

// 2. O-2/P-1: did-attach-webview count and guest state across 4 DOM actions
M[2] = async () => {
  const out = {};
  for (const kind of ['display', 'visibility', 'move', 'readd']) {
    const rows = [];
    for (let i = 0; i < 20; i++) {
      const g = await newWebview(`m2=${kind}-${i}`);
      const mark = `${kind}-${i}-${Math.random().toString(36).slice(2, 8)}`;
      await focusGuestInput(g); g.insertText('typed-' + i);
      await G(g, `__mark=${JSON.stringify(mark)};true`); await sleep(300);
      const before = await G(g, 'st()'); const idBefore = await H('wvId()');
      const n0 = attaches.length; const destroyed = []; g.once('destroyed', () => destroyed.push(Date.now()));
      await H(`act(${JSON.stringify(kind)})`); await sleep(1500);
      const idAfter = await H('wvId()');
      const ga = typeof idAfter === 'number' ? webContents.fromId(idAfter) : null;
      let after = null; try { after = ga && !ga.isDestroyed() ? await G(ga, 'st()') : null; } catch (e) { after = { err: e.message }; }
      const rec = { kind, run: i, attachesDuringAction: attaches.length - n0, idBefore, idAfter, sameGuest: idBefore === idAfter, oldGuestDestroyed: destroyed.length > 0, before, after };
      rec.stateSurvived = !!after && after.mark === mark && after.val === 'typed-' + i && after.count >= before.count;
      rec.pass = rec.attachesDuringAction === 0 && rec.sameGuest && rec.stateSurvived;
      logRec(2, rec); rows.push(rec);
    }
    const hist = {}; for (const r of rows) hist[r.attachesDuringAction] = (hist[r.attachesDuringAction] || 0) + 1;
    out[kind] = { runs: rows.length, attachesPerAction: hist, sameGuest: rows.filter((r) => r.sameGuest).length, stateSurvived: rows.filter((r) => r.stateSurvived).length, pass: rows.filter((r) => r.pass).length };
  }
  return out;
};

// 3. K0: three ways to send 20 keys to a focused guest input; which webContents fires before-input-event, where text lands
M[3] = async () => {
  const keys = 'abcdefghijklmnopqrst';
  const g = await newWebview('m3');
  const bie = [];
  const onHost = (e, input) => { if (input.type === 'keyDown') bie.push({ wc: 'host', key: input.key }); };
  const onGuest = (e, input) => { if (input.type === 'keyDown') bie.push({ wc: 'guest', key: input.key }); };
  win.webContents.on('before-input-event', onHost); g.on('before-input-event', onGuest);
  const methods = {
    [P && P.tool ? P.tool : 'xdotool']: async () => (P && (await P.available()) ? P.keys(keys) : P ? { err: P.unavailable || 'real input not available' } : notSupported),
    'host-sendInputEvent': async () => { for (const k of keys) { win.webContents.sendInputEvent({ type: 'keyDown', keyCode: k }); win.webContents.sendInputEvent({ type: 'char', keyCode: k }); win.webContents.sendInputEvent({ type: 'keyUp', keyCode: k }); await sleep(30); } return {}; },
    'guest-CDP': async () => {
      g.debugger.attach('1.3');
      for (const k of keys) {
        const base = { key: k, code: 'Key' + k.toUpperCase(), windowsVirtualKeyCode: k.toUpperCase().charCodeAt(0) };
        await g.debugger.sendCommand('Input.dispatchKeyEvent', { type: 'keyDown', text: k, ...base });
        await g.debugger.sendCommand('Input.dispatchKeyEvent', { type: 'keyUp', ...base });
        await sleep(30);
      }
      g.debugger.detach(); return {};
    }
  };
  const out = {};
  for (const [name, send] of Object.entries(methods)) {
    const focus = await focusGuestInput(g); await H('hostKeys.length=0;true'); await G(g, '__keys.length=0;true'); bie.length = 0;
    const pre = { host: await H('hstate()'), guest: await G(g, 'st()') };
    const r = await send(); await sleep(600);
    const perKey = [...keys].map((k) => { const h = bie.some((b) => b.wc === 'host' && b.key === k), gg = bie.some((b) => b.wc === 'guest' && b.key === k); return h && gg ? 'both' : h ? 'host' : gg ? 'guest' : 'none'; });
    const hist = {}; for (const p of perKey) hist[p] = (hist[p] || 0) + 1;
    const guest = await G(g, 'st()'); const host = await H('hstate()');
    const rec = { method: name, sendResult: r.err ? r.err : 'sent', focus, pre, bieHostKeyDowns: bie.filter((b) => b.wc === 'host').length, bieGuestKeyDowns: bie.filter((b) => b.wc === 'guest').length,
      beforeInputEventPerKey: hist, guestValue: guest.val, keysLandedInGuest: [...keys].filter((k, i) => guest.val[i] === k).length, guestDomKeydowns: guest.keys, hostDomKeydowns: host.hostKeys, hostInput: host.hostInput };
    rec.textLanded = guest.val === keys;
    logRec(3, rec); out[name] = rec;
  }
  win.webContents.removeListener('before-input-event', onHost); g.removeListener('before-input-event', onGuest);
  return out;
};

// 4. Fix 2: inert on the webview's ancestor while the guest input has focus; then host input .focus()
M[4] = async () => {
  if (!P) return notSupported;
  if (!(await P.available())) return { err: P.unavailable || 'real input not available' };
  const g = await newWebview('m4');
  const rows = [];
  for (let i = 0; i < 20; i++) {
    const focus = await focusGuestInput(g); await H(`hostInput.value='';$('#A').inert=false;true`);
    const pre = { host: await H('hstate()'), guest: await G(g, 'st()') };
    await H(`$('#A').inert=true;true`); await sleep(200);
    const inertOn = { host: await H('hstate()'), guest: await G(g, 'st()') };
    await P.key('x'); await sleep(250);
    const afterX = { host: await H('hstate()'), guest: await G(g, 'st()') };
    await H(`hostInput.focus();true`); await sleep(250);
    const afterHostFocus = { host: await H('hstate()'), guest: await G(g, 'st()') };
    await P.key('y'); await sleep(250);
    const afterY = { host: await H('hstate()'), guest: await G(g, 'st()') };
    await H(`$('#A').inert=false;true`);
    const rec = { run: i, focus, guestFocusedBefore: pre.guest.hasFocus && pre.guest.active === 'gi', pre, inertOn, afterX, afterHostFocus, afterY,
      xReachedGuestWhileInert: afterX.guest.val.includes('x'), focusLeftGuest: afterHostFocus.host.active === 'hostInput' && afterHostFocus.guest.hasFocus === false,
      yLanded: afterY.host.hostInput.includes('y') ? 'host' : afterY.guest.val.includes('y') ? 'guest' : 'none' };
    logRec(4, rec); rows.push(rec);
  }
  const c = (f) => rows.filter(f).length;
  return { runs: rows.length, guestFocusedBefore: c((r) => r.guestFocusedBefore), inertBlurredGuest: c((r) => r.inertOn.guest.hasFocus === false), xReachedGuestWhileInert: c((r) => r.xReachedGuestWhileInert), focusLeftGuest: c((r) => r.focusLeftGuest),
    yLandedHost: c((r) => r.yLanded === 'host'), yLandedGuest: c((r) => r.yLanded === 'guest'), yLandedNone: c((r) => r.yLanded === 'none'),
    hostActiveAfterFocus: [...new Set(rows.map((r) => r.afterHostFocus.host.active))], guestActiveAfterFocus: [...new Set(rows.map((r) => r.afterHostFocus.guest.active))],
    guestHasFocusAfterFocus: [...new Set(rows.map((r) => r.afterHostFocus.guest.hasFocus))] };
};

// 5. guest confirm('x'): time to return, return value, screenshot 500 ms after the call
M[5] = async () => {
  const rows = [];
  for (let i = 0; i < 10; i++) {
    let g = await newWebview('m5=' + i);
    let result = null;
    const onMsg = (e, ...rest) => { const m = e.message ?? rest[1] ?? ''; if (String(m).startsWith('A0CONFIRM ')) result = { atMain: Date.now(), ...JSON.parse(String(m).slice(10)) }; };
    g.on('console-message', onMsg);
    const t0 = Date.now();
    G(g, `setTimeout(()=>{const t=performance.now();const r=confirm('x');console.log('A0CONFIRM '+JSON.stringify({r,ms:+(performance.now()-t).toFixed(1)}))},0);true`).catch(() => {});
    await sleep(500);
    const shotFile = path.join(OUT, `m5-run${i}.png`);
    const shot = P ? await P.screenshot(shotFile) : notSupported;
    const windowsAt500 = P ? await P.windows() : null;
    const returnedBy500 = !!result;
    await waitFor(() => result, 4500);
    let dismissed = null;
    if (!result && P && (await P.available())) { await P.key('Return'); dismissed = 'Return'; await waitFor(() => result, 3000); }
    else if (!result) {
      // no real key input: end the dialog by removing the webview (destroys the guest) and record what that does
      const gid = g.id; await H(`$('webview').remove();true`); dismissed = 'webview-removed';
      await waitFor(() => g.isDestroyed() || result, 3000); await sleep(300);
      const after = P ? await P.windows() : null;
      logRec(5, { run: i, step: 'after-webview-removed', guestId: gid, guestDestroyed: g.isDestroyed(), returnedAfterRemove: !!result, windowsAfterRemove: after,
        hostResponsive: await Promise.race([H('1+1'), sleep(2000).then(() => 'timeout')]) });
      if (P) await P.screenshot(path.join(OUT, `m5-run${i}-after-remove.png`));
    }
    const rec = { run: i, returnedBy500, result, msToReturnMeasuredInGuest: result ? result.ms : null, msToReturnSeenByMain: result ? result.atMain - t0 : null,
      dismissedWith: dismissed, screenshot: shot.err ? shot.err : path.basename(shotFile), windowsAt500, guestAlive: !g.isDestroyed() };
    logRec(5, rec); rows.push(rec);
    if (!g.isDestroyed()) g.removeListener('console-message', onMsg);
  }
  return { runs: rows.length, returned: rows.filter((r) => r.result).length, values: [...new Set(rows.map((r) => r.result ? r.result.r : 'no-return'))],
    msInGuest: rows.map((r) => r.msToReturnMeasuredInGuest), returnedWithin500: rows.filter((r) => r.returnedBy500).length, neededDismiss: rows.filter((r) => r.dismissedWith).length };
};

// ---------- main ----------
app.whenReady().then(async () => {
  await new Promise((r) => server.listen(0, '127.0.0.1', r)); PORT = server.address().port;
  await makeWindow(); await sleep(500);
  const summary = { started: new Date().toISOString(), screen: SCREEN, platform: process.platform, arch: process.arch, versions: process.versions, argv: process.argv.slice(1),
    realInput: P ? { tool: P.tool, available: await P.available(), version: P.toolVersion && ((await P.available()) || process.platform !== 'linux') ? await P.toolVersion() : null, ifUnavailable: P.unavailable } : null,
    buildInfo: null, results: {} };
  const bi = arg('build-info'); if (bi) { try { summary.buildInfo = JSON.parse(fs.readFileSync(bi, 'utf8')); } catch (e) { summary.buildInfo = 'ERR ' + e.message; } }
  for (const m of ONLY) {
    try { summary.results['m' + m] = await M[m](); } catch (e) { summary.results['m' + m] = { error: e.stack }; console.log('[a0] m' + m + ' failed', e.stack); }
    fs.writeFileSync(path.join(OUT, 'summary.json'), JSON.stringify(summary, null, 1));
  }
  summary.finished = new Date().toISOString();
  fs.writeFileSync(path.join(OUT, 'summary.json'), JSON.stringify(summary, null, 1));
  console.log('[a0] done', OUT);
  app.exit(0);
});
