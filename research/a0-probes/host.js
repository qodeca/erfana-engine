// Host page helpers. main.js drives them with executeJavaScript.
const $ = (s) => document.querySelector(s);
const now = () => performance.now();
window.T = [];
window.hostKeys = [];
document.addEventListener('keydown', (e) => hostKeys.push({ key: e.key, target: e.target.id || e.target.tagName }), true);
window.snap = (wv) => {
  if (!wv) return { wv: false };
  const sr = wv.shadowRoot;
  if (!sr) return { sr: false };
  const e = sr.querySelector('embed');
  return { sr: true, kids: [...sr.children].map((c) => c.tagName), embed: !!e, contentId: e ? e.getAttribute('data-content-id') : null, type: e ? e.getAttribute('type') : null };
};
window.mark = (at) => { T.push({ at, t: now(), ...snap($('webview')) }); return true; };
window.mk = (src) => {
  const old = $('webview'); if (old) old.remove();
  for (const id of ['A', 'B']) { $('#' + id).style.display = ''; $('#' + id).style.visibility = ''; $('#' + id).inert = false; }
  T.length = 0;
  const wv = document.createElement('webview');
  T.push({ at: 'createElement', t: now(), ...snap(wv) });
  wv.setAttribute('src', src);
  T.push({ at: 'setAttribute-src', t: now(), ...snap(wv) });
  $('#wrap').appendChild(wv);
  T.push({ at: 'appendChild', t: now(), ...snap(wv) });
  if (wv.shadowRoot) new MutationObserver(() => T.push({ at: 'shadow-mutation', t: now(), ...snap(wv) })).observe(wv.shadowRoot, { childList: true, subtree: true, attributes: true });
  for (const ev of ['did-start-loading', 'did-attach', 'dom-ready', 'did-finish-load'])
    wv.addEventListener(ev, () => T.push({ at: ev + '(dom)', t: now(), ...snap(wv) }));
  queueMicrotask(() => T.push({ at: 'microtask-after-append', t: now(), ...snap(wv) }));
  setTimeout(() => T.push({ at: 'setTimeout0', t: now(), ...snap(wv) }), 0);
  return true;
};
window.wvId = () => { const wv = $('webview'); try { return wv.getWebContentsId(); } catch (e) { return 'ERR ' + e.message; } };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
// O-2/P-1 actions. #A is the ancestor of #wrap, which holds the webview; #B is another parent.
window.act = async (kind) => {
  const wv = $('webview');
  if (kind === 'display') { $('#A').style.display = 'none'; await sleep(500); $('#A').style.display = ''; }
  else if (kind === 'visibility') { $('#A').style.visibility = 'hidden'; await sleep(500); $('#A').style.visibility = ''; }
  else if (kind === 'move') { $('#B').appendChild(wv); }
  else if (kind === 'readd') { const p = wv.parentElement; wv.remove(); await sleep(300); p.appendChild(wv); }
  else throw new Error('unknown action ' + kind);
  return true;
};
window.active = () => (document.activeElement ? (document.activeElement.id || document.activeElement.tagName) : null);
window.hstate = () => ({ active: active(), hasFocus: document.hasFocus(), hostInput: $('#hostInput').value, hostKeys: hostKeys.length });
