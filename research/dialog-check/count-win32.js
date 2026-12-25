// Windows: the visible dialog boxes of this process, counted by boxes-windows.ps1. A count that is not a number is an error, never 0.
const { execFile } = require('node:child_process');
const path = require('node:path');
const powershell = path.join(process.env.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
const args = ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', path.join(__dirname, 'boxes-windows.ps1'), '-ProcessId', String(process.pid)];
// Not execFileSync: the main process must stay free while PowerShell starts.
module.exports = () => new Promise((resolve, reject) => {
  execFile(powershell, args, { encoding: 'utf8', windowsHide: true, timeout: 30000 }, (error, stdout, stderr) => {
    if (error) reject(new Error(`boxes-windows.ps1 failed: ${stderr || (error.killed ? 'no answer in 30 s' : error.message)}`));
    else if (!/^\d+\s*$/.test(stdout)) reject(new Error(`boxes-windows.ps1 printed no number: ${JSON.stringify(stdout)}`));
    else resolve(Number(stdout));
  });
});
