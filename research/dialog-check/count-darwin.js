// macOS: the visible windows of this app without its own BrowserWindows, counted by boxes-macos.swift.
// The Swift file is compiled once per run, next to the user data of the run.
const { app, BrowserWindow } = require('electron');
const { execFileSync } = require('node:child_process');
const path = require('node:path');
let counter;
module.exports = () => {
  if (!counter) {
    const file = path.join(app.getPath('userData'), 'boxes-macos');
    execFileSync('swiftc', ['-O', path.join(__dirname, 'boxes-macos.swift'), '-o', file]);
    counter = file;
  }
  const own = BrowserWindow.getAllWindows().map((w) => w.getMediaSourceId().split(':')[1]);
  const out = execFileSync(counter, [String(process.pid), ...own], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
  if (!/^\d+$/.test(out)) throw new Error(`counter: ${out}`);
  return Number(out);
};
