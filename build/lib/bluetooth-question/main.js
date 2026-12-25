// Makes macOS ask "Allow … to use Bluetooth?" before the engine tests start, if it has no answer yet (issue #46).
// navigator.serial.requestPort() also looks for Bluetooth ports. Until a person answers the question, macOS
// blocks the main thread of the app, so this app cannot time itself out: ask_bluetooth_question does that.
const { app, BrowserWindow } = require('electron');
const path = require('path');

app.whenReady().then(async () => {
  const w = new BrowserWindow({ show: false });
  await w.loadFile(path.join(__dirname, 'blank.html'));
  const answer = await w.webContents.executeJavaScript(
    'navigator.serial.requestPort().then(() => "a port", (error) => error.name)',
    true
  );
  // No 'select-serial-port' listener, so no port is chosen: this is the normal answer.
  console.log(`bluetooth question: requestPort() answered ${answer}`);
  app.exit(answer === 'NotFoundError' ? 0 : 1);
}).catch((error) => {
  console.error(error);
  app.exit(1);
});
