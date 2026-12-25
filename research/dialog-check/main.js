// Which message boxes stay on screen after their page is gone? The same cases on each engine (engine issue #16).
//   <electron> research/dialog-check --out=<file>     exit code 0: the run is valid; 1: a control failed; 2: wrong use
// The count is of REAL boxes on the screen, not of calls: count-<platform>.js exports a function that returns it.
// host: plain (window) | view (WebContentsView) | webview (guest) | app-box (a box of the app itself).
// act:  what happens to the page while its box is open.
const { app, BrowserWindow, WebContentsView, dialog } = require('electron');
const fs = require('node:fs');

const OUT = app.commandLine.getSwitchValue('out');
const countBoxes = require(`./count-${process.platform}.js`);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Every box gets a title of its own, so that a counter can tell it from other windows.
let calls = 0;
const showMessageBox = dialog.showMessageBox;
dialog.showMessageBox = (...a) => { a[a.length - 1].title = `BOX-${++calls}`; return showMessageBox(...a); };

process.on('uncaughtException', (e) => { console.log('UNCAUGHT', e.message); });
process.on('unhandledRejection', (e) => { console.log('UNHANDLED', e && e.message); app.exit(9); });
app.on('window-all-closed', () => {});

const page = 'data:text/html,<h1>page</h1>';
const CASES = [
  ['plain', 'nothing'], ['plain', 'navigate'], ['plain', 'reload'], ['plain', 'close'], ['plain', 'destroy'],
  ['view', 'nothing'], ['view', 'remove-view'], ['view', 'wc-close'],
  ['webview', 'nothing'], ['webview', 'navigate'], ['webview', 'remove'], ['webview', 'guest-destroy'],
  ['webview', 'host-reload'], ['webview', 'host-close'], ['webview', 'host-destroy'],
  ['app-box', 'other-page-destroyed']];
// The controls: these boxes must stay on every engine. Without them, "0 boxes left" could mean a broken counter.
const isControl = (act) => act === 'nothing' || act === 'other-page-destroyed';

async function runCase(kind, host, act) {
  const before = await countBoxes();
  const keep = new BrowserWindow({ width: 300, height: 200 });
  const w = new BrowserWindow({ width: 800, height: 600, webPreferences: { webviewTag: true } });
  let view, wc;
  if (host === 'webview') {
    const attached = new Promise((r) => w.webContents.once('did-attach-webview', (e, guest) => r(guest)));
    await w.loadURL(`data:text/html,<webview id=w style="width:600px;height:400px" src="${page}"></webview>`);
    wc = await attached;
  } else {
    await w.loadURL(page); wc = w.webContents;
    if (host === 'view') {
      view = new WebContentsView(); w.contentView.addChildView(view); view.setBounds({ x: 0, y: 0, width: 500, height: 400 });
      wc = view.webContents; await wc.loadURL(page);
    }
  }
  await sleep(300);
  const own = new AbortController();
  if (host === 'app-box') dialog.showMessageBox(keep, { message: 'app', buttons: ['OK'], signal: own.signal }).catch(() => {});
  else wc.executeJavaScript(`setTimeout(()=>${kind}('x'),0);1`).catch(() => {});
  await sleep(700);
  const shown = await countBoxes() - before;
  const acts = {
    nothing() {}, reload: () => wc.reload(), close: () => w.close(), destroy: () => w.destroy(),
    navigate: () => { wc.loadURL('data:text/html,<h1>two</h1>').catch(() => {}); },
    'remove-view': () => w.contentView.removeChildView(view), 'wc-close': () => wc.close(),
    remove: () => w.webContents.executeJavaScript('document.getElementById("w").remove();1'),
    'guest-destroy': () => wc.destroy(), 'host-reload': () => w.webContents.reload(),
    'host-close': () => w.close(), 'host-destroy': () => w.destroy(), 'other-page-destroyed': () => w.destroy()
  };
  await acts[act]();
  await sleep(900);
  const result = { kind, host, act, shown, left: await countBoxes() - before, pageGone: wc.isDestroyed(), windowGone: w.isDestroyed() };
  own.abort(); if (!w.isDestroyed()) w.destroy(); keep.destroy(); await sleep(300);
  return result;
}

app.whenReady().then(async () => {
  if (!OUT) { console.error('usage: <electron> research/dialog-check --out=<file>'); return app.exit(2); }
  const results = [];
  for (const kind of ['confirm', 'alert']) {
    for (const [host, act] of CASES) { const r = await runCase(kind, host, act); results.push(r); console.log('RES', JSON.stringify(r)); }
  }
  const { electron, chrome } = process.versions;
  fs.writeFileSync(OUT, JSON.stringify({ versions: { electron, chrome }, platform: process.platform, results }, null, 1));
  const bad = results.filter((r) => r.shown !== 1 || (isControl(r.act) && r.left !== 1));
  for (const r of bad) console.log('NOT VALID', JSON.stringify(r));
  console.log(`${results.length} cases, ${bad.length} not valid`);
  app.exit(bad.length ? 1 : 0);
});
