// Full screen activation probe (engine issue #1): may a page go full screen, with and without a user click, when the
// app's `automatic-fullscreen` permission check answers deny? Prints one JSON object with the result of every case.
//   <Electron binary> research/fullscreen-activation --out=<file> [--only=click,no-click]
//   <Electron binary> research/fullscreen-activation --out=<file> --rules   (key press and second window; exit code 1 on a wrong result)
// `fullscreen` itself is granted (check and request), as Erfana does. The page sits in a WebContentsView, as in
// Erfana; the webview cases use a <webview> guest. Every case has its own window and its own session, because
// Chromium keeps a per-origin cooldown after full screen ends.
// The windows really go full screen: run it on a logged-in, unlocked desktop and leave the machine alone.
const { app, BrowserWindow, WebContentsView, session } = require('electron');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');

const arg = (name, fallback) => {
  const hit = process.argv.find((a) => a.startsWith(`--${name}=`));
  return hit ? hit.slice(name.length + 3) : fallback;
};
const OUT = path.resolve(arg('out', 'result.json'));
const ONLY = arg('only', '');
const RULES_ONLY = process.argv.includes('--rules');
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const EXPIRED_MS = 6000; // transient activation lasts 5 s in Chromium

function serve() {
  return new Promise((resolve) => {
    const server = http.createServer((req, res) => {
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
      res.end(fs.readFileSync(path.join(__dirname, 'page.html')));
    });
    server.listen(0, '127.0.0.1', () => resolve(server.address().port));
  });
}

let count = 0;
// kind: 'view', 'webview', or either with '-unfocused': then the window's own document holds the focus, as when the
// app's toolbar was used last, and the synthetic click does not move it.
async function open(port, kindAndFocus) {
  const [kind, unfocused] = kindAndFocus.split('-');
  const ses = session.fromPartition(`fullscreen-${++count}`);
  const checks = {};
  ses.setPermissionCheckHandler((_contents, permission) => {
    checks[permission] = (checks[permission] || 0) + 1;
    return permission !== 'automatic-fullscreen';
  });
  ses.setPermissionRequestHandler((_contents, permission, done) => done(permission === 'fullscreen'));
  const win = new BrowserWindow({ width: 800, height: 600, webPreferences: { webviewTag: kind === 'webview' } });
  const url = `http://127.0.0.1:${port}/`;
  let page;
  if (kind === 'webview') {
    const attached = new Promise((resolve) => win.webContents.once('did-attach-webview', (_event, guest) => resolve(guest)));
    const html = '<style>html,body{margin:0;height:100%}webview{width:100%;height:100%}</style>' +
      `<webview partition="fullscreen-${count}" allowfullscreen src="${url}"></webview>`;
    await win.loadURL(`data:text/html,${encodeURIComponent(html)}`);
    page = await attached;
    while (page.isLoading() || !page.getURL().startsWith(url)) await sleep(50);
  } else {
    await win.loadURL('data:text/html,<body tabindex=0>host'); // a loaded document can take the focus
    const view = new WebContentsView({ webPreferences: { session: ses } });
    win.contentView.addChildView(view);
    const fit = () => { const [width, height] = win.getContentSize(); view.setBounds({ x: 0, y: 0, width, height }); };
    fit(); win.on('resize', fit);
    page = view.webContents;
    await page.loadURL(url);
  }
  let tries = 0;
  app.focus({ steal: true }); win.focus(); (unfocused ? win.webContents : page).focus();
  await sleep(500);
  // Window activation can hand the focus back to the page, so check, and ask again until it stays with the host.
  // Not for a guest: there isFocused() also answers for the window on engines where the guest is an inner page.
  for (let i = 0; unfocused && kind === 'view' && i < 40; i++) {
    if (page.isFocused()) { win.webContents.focus(); i = 0; if (++tries > 40) throw new Error('the page keeps the focus'); }
    else if (i >= 5) break;
    await sleep(50);
  }
  const focusedBefore = page.isFocused();
  return { win, page, checks, focusedBefore, js: (code) => page.executeJavaScript(code, false) }; // false: no user gesture
}

// sendInputEvent() reaches only the page's own process; the debugger's input is routed to an out-of-process frame.
async function click(page, inFrame) {
  const at = { x: 50, y: 50, button: 'left', clickCount: 1 };
  if (!inFrame) {
    for (const type of ['mouseMove', 'mouseDown', 'mouseUp']) page.sendInputEvent({ type, ...at });
    return;
  }
  page.debugger.attach('1.3');
  for (const type of ['mousePressed', 'mouseReleased']) await page.debugger.sendCommand('Input.dispatchMouseEvent', { type, ...at });
  page.debugger.detach();
}
// A real key event, as sendInputEvent() makes it: key down, character, key up.
function pressKey(page) {
  for (const type of ['rawKeyDown', 'char', 'keyUp']) page.sendInputEvent({ type, keyCode: 'F' });
}
// Runs `body` in the handler of the next key press F in the page and returns its result.
async function inKey(ctx, body) {
  await ctx.js(`onNextKey(${body})`);
  for (let i = 0; i < 5; i++) {
    pressKey(ctx.page);
    for (let j = 0; j < 20; j++) { if (await ctx.js('pressed')) break; await sleep(50); }
    if (await ctx.js('pressed')) break;
  }
  return ctx.js('keyResult');
}
// Clicks; the page asks 1 s later. A second window is open. With `leave`, it becomes the active one in that second.
async function askLate(ctx, leave) {
  const other = new BrowserWindow({ width: 300, height: 200, show: false });
  other.showInactive();
  await sleep(300);
  const result = inClick(ctx, "async () => { await new Promise((r) => setTimeout(r, 1000)); return ask('a'); }");
  while (!(await ctx.js('clicked'))) await sleep(20);
  if (leave) {
    other.focus();
    for (let i = 0; i < 40 && (ctx.win.isFocused() || !other.isFocused()); i++) await sleep(20);
  }
  const windows = { windowActive: ctx.win.isFocused(), otherActive: other.isFocused() };
  const value = { ...(await result), ...windows };
  other.destroy();
  return value;
}
// Clicks, runs `body` in the click handler of `frame` (default: the page) and returns its result.
async function inClick(ctx, body, frame = ctx.page.mainFrame) {
  await frame.executeJavaScript(`onNextClick(${body})`, false);
  // On a busy machine a synthetic click can come before the page's first frame and get lost: send it again, but
  // only while the page has seen none.
  for (let i = 0; i < 5; i++) {
    await click(ctx.page, frame !== ctx.page.mainFrame);
    for (let j = 0; j < 20; j++) { if (await frame.executeJavaScript('clicked', false)) break; await sleep(50); }
    if (await frame.executeJavaScript('clicked', false)) break;
  }
  return frame.executeJavaScript('clickResult', false);
}
async function addFrame(ctx, port, allow) {
  await ctx.js(`new Promise((resolve) => { const f = document.createElement('iframe'); ${allow ? "f.allow = 'fullscreen';" : ''}
    f.onload = () => resolve(true); f.src = 'http://localhost:${port}/'; document.body.append(f); })`);
  await sleep(500);
  return ctx.page.mainFrame.frames[0];
}

const CASES = {
  'click': ['view', (ctx) => inClick(ctx, "() => ask('a')")],
  'no-click': ['view', (ctx) => ctx.js("ask('a')")],
  'one-click-used-twice': ['view', (ctx) => inClick(ctx, "async () => ({ first: await ask('a'), second: await ask('b') })")],
  'one-click-used-twice-after-exit': ['view', (ctx) => inClick(ctx, "async () => { const first = await ask('a'); const exit = await leave(); return { first, exit, second: await ask('b') }; }")],
  'expired-click': ['view', (ctx) => inClick(ctx, `async () => { await new Promise((r) => setTimeout(r, ${EXPIRED_MS})); return ask('a'); }`)],
  'frame-with-permission-click': ['view', async (ctx, port) => inClick(ctx, "() => ask('a')", await addFrame(ctx, port, true))],
  'frame-with-permission-no-click': ['view', async (ctx, port) => (await addFrame(ctx, port, true)).executeJavaScript("ask('a')", false)],
  'frame-without-permission-click': ['view', async (ctx, port) => inClick(ctx, "() => ask('a')", await addFrame(ctx, port, false))],
  'no-click-right-after-exit': ['view', async (ctx) => {
    const first = await inClick(ctx, "() => ask('a')");
    const exit = await ctx.js('leave()');
    return { first, exit, second: await ctx.js("ask('b')") };
  }],
  'new-click-right-after-exit': ['view', async (ctx) => {
    const first = await inClick(ctx, "() => ask('a')");
    const exit = await ctx.js('leave()');
    await sleep(1500); // the macOS exit animation; still inside Chromium's 5 s cooldown
    return { first, exit, second: await inClick(ctx, "() => ask('b')") };
  }],
  'webview-click': ['webview', (ctx) => inClick(ctx, "() => ask('a')")],
  'webview-no-click': ['webview', (ctx) => ctx.js("ask('a')")],
  'unfocused-click': ['view-unfocused', (ctx) => inClick(ctx, "() => ask('a')")],
  'unfocused-no-click': ['view-unfocused', (ctx) => ctx.js("ask('a')")],
  'unfocused-one-click-used-twice': ['view-unfocused', (ctx) => inClick(ctx, "async () => ({ first: await ask('a'), second: await ask('b') })")],
  'unfocused-expired-click': ['view-unfocused', (ctx) => inClick(ctx, `async () => { await new Promise((r) => setTimeout(r, ${EXPIRED_MS})); return ask('a'); }`)],
  'unfocused-webview-click': ['webview-unfocused', (ctx) => inClick(ctx, "() => ask('a')")],
  'unfocused-webview-no-click': ['webview-unfocused', (ctx) => ctx.js("ask('a')")],
};
// Spec 027, AC-005 and AC-026: a key press instead of a click, and a second window. Not in the recorded values of
// Electron 44.9.3 (rule 027-FR-021 is newer than Electron 44), so they have their own expected values here.
const entered = { outcome: 'entered', element: 'a' };
const RULES = {
  'key-press': ['view', (ctx) => inKey(ctx, "() => ask('a')"), entered],
  'webview-key-press': ['webview', (ctx) => inKey(ctx, "() => ask('a')"), entered],
  'late-same-window': ['view', (ctx) => askLate(ctx, false), { ...entered, windowActive: true, otherActive: false }],
  'late-other-window': ['view', (ctx) => askLate(ctx, true), { outcome: 'rejected', error: 'not granted', element: null, windowActive: false, otherActive: true }],
  'webview-late-same-window': ['webview', (ctx) => askLate(ctx, false), { ...entered, windowActive: true, otherActive: false }],
  'webview-late-other-window': ['webview', (ctx) => askLate(ctx, true), { outcome: 'rejected', error: 'not granted', element: null, windowActive: false, otherActive: true }],
};

app.on('window-all-closed', () => {});
app.whenReady().then(async () => {
  const port = await serve();
  const result = { electron: process.versions.electron, chrome: process.versions.chrome, platform: `${process.platform}-${process.arch}`, cases: {} };
  let wrong = 0;
  for (const [name, [kind, body, expected]] of Object.entries(RULES_ONLY ? RULES : CASES)) {
    if (ONLY && !ONLY.split(',').includes(name)) continue;
    const ctx = await open(port, kind);
    let value;
    try { value = await Promise.race([body(ctx, port), sleep(25000).then(() => ({ outcome: 'case-timeout' }))]); } catch (error) { value = { outcome: 'probe-error', error: String(error) }; }
    result.cases[name] = value;
    const same = !expected || Object.keys({ ...expected, ...value }).every((key) => value[key] === expected[key]);
    if (!same) wrong++;
    console.log(JSON.stringify({ name, ...(expected && { ok: same }), value, focusedBefore: ctx.focusedBefore, checks: ctx.checks }));
    await ctx.js('leave()').catch(() => {});
    await sleep(1200);
    ctx.win.destroy();
    await sleep(300);
  }
  fs.mkdirSync(path.dirname(OUT), { recursive: true });
  fs.writeFileSync(OUT, JSON.stringify(result, null, 2) + '\n');
  app.exit(wrong ? 1 : 0);
});
