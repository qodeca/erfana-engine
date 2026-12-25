// Select outline (fix 4) on an ordinary element in a scrolling area, in a <webview> as in Erfana's page.
// Scrolls the area and the whole page to several places and compares where the green line is with where it must be: 4 px around the
// magenta element and never outside the area. Saves one screenshot per place.
//   <Electron binary> plain-element --out=<dir> --label=<before|after>       exits 0 when every place is right
const { app, BrowserWindow } = require('electron');
const fs = require('node:fs');
const path = require('node:path');

const arg = (name, fallback) => {
  const hit = process.argv.find((a) => a.startsWith(`--${name}=`));
  return hit ? hit.slice(name.length + 3) : fallback;
};
const OUT = path.resolve(arg('out', path.join(__dirname, 'out')));
const LABEL = arg('label', 'run');
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const LINE = 4;
const AREA = { left: 100, top: 100, right: 500, bottom: 400 }; // #scroller
const TARGET = { left: 150, top: 500, right: 350, bottom: 580 }; // #target with the area at scroll 0
// [name, scroll of the area, scroll of the whole page]; the page scroll moves the area and the element together.
const PLACES = [
  ['outside', 0, 0], ['at the bottom edge', 100, 0], ['in view', 250, 0], ['at the top edge', 440, 0],
  ['page scrolled, in view', 250, 60], ['page scrolled, at the top edge', 440, 60]
];

// The box around every green pixel, in DIP; null when there is none.
function greenBox(image) {
  const { width } = image.getSize();
  const bitmap = image.toBitmap(); // BGRA, in device pixels
  const scale = Math.sqrt(bitmap.length / 4 / (width * image.getSize().height));
  const row = Math.round(width * scale);
  let box = null;
  for (let i = 0; i < bitmap.length; i += 4) {
    if (!(bitmap[i + 1] > 200 && bitmap[i] < 90 && bitmap[i + 2] < 90)) continue;
    const x = (i / 4) % row; const y = Math.floor(i / 4 / row);
    box = box ? { left: Math.min(box.left, x), top: Math.min(box.top, y), right: Math.max(box.right, x + 1), bottom: Math.max(box.bottom, y + 1) }
      : { left: x, top: y, right: x + 1, bottom: y + 1 };
  }
  return box && Object.fromEntries(Object.entries(box).map(([key, value]) => [key, value / scale]));
}
function expectedBox(scrollTop, pageTop) {
  const box = {
    left: TARGET.left - LINE, right: TARGET.right + LINE,
    top: Math.max(TARGET.top - scrollTop - LINE, AREA.top), bottom: Math.min(TARGET.bottom - scrollTop + LINE, AREA.bottom)
  };
  if (box.top >= box.bottom) return null;
  return { ...box, top: box.top - pageTop, bottom: box.bottom - pageTop };
}

app.whenReady().then(async () => {
  fs.mkdirSync(OUT, { recursive: true });
  const win = new BrowserWindow({ width: 800, height: 600, useContentSize: true, webPreferences: { webviewTag: true } });
  const attached = new Promise((resolve) => win.webContents.once('did-attach-webview', (_event, guest) => resolve(guest)));
  await win.loadURL(`data:text/html,${encodeURIComponent(`<style>html,body{margin:0;height:100%}webview{width:100%;height:100%}</style><webview src="file://${path.join(__dirname, 'page.html')}"></webview>`)}`);
  const guest = await attached;
  if (guest.isLoading() || !guest.getURL().startsWith('file:')) await new Promise((resolve) => guest.once('did-finish-load', resolve));
  guest.debugger.attach('1.3');
  const send = (method, params) => guest.debugger.sendCommand(method, params);
  await send('DOM.enable');
  const { result } = await send('Runtime.evaluate', { expression: "document.getElementById('target')" });
  await send('Overlay.setPersistentOutline', { outlineId: 'a', objectId: result.objectId, style: { color: { r: 0, g: 255, b: 0, a: 1 }, width: LINE } });
  const results = { electron: process.versions.electron, label: LABEL, places: {} };
  let right = true;
  for (const [place, scrollTop, pageTop] of PLACES) {
    await guest.executeJavaScript(`document.getElementById('scroller').scrollTop = ${scrollTop}`);
    const at = await guest.executeJavaScript(`scrollTo(0, ${pageTop}); [document.getElementById('scroller').scrollTop, scrollY]`);
    if (at[0] !== scrollTop || at[1] !== pageTop) throw new Error(`could not scroll to ${place}: ${at}`);
    await sleep(700);
    const image = await win.webContents.capturePage();
    fs.writeFileSync(path.join(OUT, `${LABEL}-scroll-${scrollTop}${pageTop ? `-page-${pageTop}` : ''}.png`), image.toPNG());
    const line = greenBox(image); const expected = expectedBox(scrollTop, pageTop);
    const ok = line === null || expected === null ? line === expected : Object.keys(expected).every((key) => Math.abs(line[key] - expected[key]) <= 0.5);
    right = right && ok;
    results.places[place] = { scrollTop, pageTop, line, expected, ok };
    console.log(JSON.stringify({ place, ...results.places[place] }));
  }
  fs.writeFileSync(path.join(OUT, `result-${LABEL}.json`), JSON.stringify(results, null, 2) + '\n');
  app.exit(right ? 0 : 1);
}).catch((error) => {
  console.error(error);
  app.exit(2);
});
