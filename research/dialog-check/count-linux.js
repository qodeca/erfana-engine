// Linux (X11): the visible windows whose title starts with BOX-, read from the X server by boxes.py.
const { execFileSync } = require('node:child_process');
const path = require('node:path');
module.exports = () => execFileSync('python3', ['-I', path.join(__dirname, 'boxes.py')], { encoding: 'utf8' }).split('\n').filter(Boolean).length;
