// Crashes on purpose, to check that a crash report can be read with the kept crash files (build/BUILD.md § 5 and § 8).
//   <electron> research/crash-check --dumps=<new folder>
const { app, crashReporter } = require('electron');
const path = require('node:path');

const dumps = app.commandLine.getSwitchValue('dumps');
if (!dumps) {
  console.error('usage: <electron> research/crash-check --dumps=<new folder>');
  app.exit(2);
} else {
  app.setPath('userData', path.resolve(dumps, 'user-data'));
  app.setPath('crashDumps', path.resolve(dumps));
  crashReporter.start({ uploadToServer: false });
  app.whenReady().then(() => {
    console.log(`Electron ${process.versions.electron} crashes now, on purpose`);
    setTimeout(() => process.crash(), 1000);
  });
}
