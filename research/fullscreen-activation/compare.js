// Compares two probe results case by case: node compare.js <expected.json> <actual.json>. Exits 1 on any difference.
const fs = require('node:fs');
const [expected, actual] = process.argv.slice(2, 4).map((file) => JSON.parse(fs.readFileSync(file, 'utf8')));
const sorted = (value) => (value && typeof value === 'object'
  ? Object.fromEntries(Object.keys(value).sort().map((key) => [key, sorted(value[key])])) : value);
const text = (value) => JSON.stringify(sorted(value));
let different = 0;
for (const name of new Set([...Object.keys(expected.cases), ...Object.keys(actual.cases)])) {
  const same = text(expected.cases[name]) === text(actual.cases[name]);
  if (!same) different++;
  console.log(`${same ? 'same ' : 'DIFF '} ${name}: ${text(actual.cases[name])}${same ? '' : `   expected ${text(expected.cases[name])}`}`);
}
console.log(`${actual.electron} against ${expected.electron}: ${different} different of ${Object.keys(expected.cases).length}`);
process.exit(different ? 1 : 0);
