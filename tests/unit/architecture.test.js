const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '../../web');
const pure = [
  'shared/format.js',
  'session/session.js',
  'progress/progress.js',
  'sound/sound.js',
  'calendar/calendar.js'
];

test('pure domain modules do not depend on DOM native bridges or adapters', () => {
  for (const file of pure) {
    const source = fs.readFileSync(path.join(root, file), 'utf8');
    assert.doesNotMatch(source, /\b(?:window|document|webkit|localStorage|AudioContext)\b/, file);
    for (const [, dependency] of source.matchAll(/from\s+['"]([^'"]+)['"]/g)) {
      const target = path.relative(
        root,
        path.resolve(path.dirname(path.join(root, file)), dependency)
      );
      assert.ok(pure.includes(target), `${file} imports ${target}`);
    }
  }
});

test('only native-bridge accesses webkit and views never import adapters', () => {
  for (const file of fs
    .readdirSync(root, { recursive: true })
    .filter((file) => file.endsWith('.js'))) {
    const source = fs.readFileSync(path.join(root, file), 'utf8');
    if (file !== 'shared/native-bridge.js') assert.doesNotMatch(source, /\.webkit\b/, file);
    if (file.endsWith('-view.js'))
      assert.doesNotMatch(source, /from\s+['"][^'"]*(?:-client|-player|native-bridge)/, file);
  }
});
