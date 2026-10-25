const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createPlaybackIntent } = require('../../../web/sound/playback-intent.js');
const { nativeStatus } = require('../../../web/shared/native-status.js');

test('bridge audio requests retain exact wire keys values and sequence', () => {
  const requests = [];
  const intent = createPlaybackIntent({
    state: { settings: { sound: 'youtube', volume: 23, trackID: 'a', youtubeURL: 'https://example.com' }, active: { id: 'session' } },
    engine: { reportsPlayback: true, request: value => requests.push(value) },
    persist() {}, notify() {}, onChange() {}
  });
  intent.requestAudio('play');
  intent.stopSound(true);
  assert.deepEqual(requests, [
    { action: 'play', sound: 'youtube', volume: 23, trackID: 'a', playlistURL: 'https://example.com', youtubeShuffleEnabled: true, sessionID: 'session', requestId: 1 },
    { action: 'pause', sound: 'youtube', volume: 23, trackID: 'a', playlistURL: 'https://example.com', youtubeShuffleEnabled: true, sessionID: 'session', requestId: 2, managedOnly: true }
  ]);
});

test('native status retains exact wire shape including ready defaults', () => {
  assert.deepEqual(nativeStatus({ active: null, elapsed: 0, remaining: 60000, today: 'Hoy',
    settings: { sound: 'white', volume: 20, trackID: '' }, playback: { trackName: '', tracks: [] }, audio: false }), {
    text: '◒', tooltip: 'Deep Work · Hoy', running: false, phase: 'ready', remaining: '01:00', mode: 'timer', progress: 0,
    objective: 'Deep work', audio: false, worked: '0 min', sound: 'white', volume: 20,
    trackName: '', tracks: [], trackID: '', audioError: false
  });
});

const fs = require('node:fs');
const path = require('node:path');
const protocol = require('../../../web/shared/protocol.js');
test('JS and Swift use identical channel action command sound and state vocabulary', () => {
  const swift = fs.readFileSync(path.resolve(__dirname, '../../../native/Protocol/BridgeProtocol.swift'), 'utf8');
  for (const [js, native] of Object.entries({ Channels: 'BridgeChannel', AudioActions: 'AudioAction',
    HapticKinds: 'HapticKind', CalendarActions: 'CalendarAction', CalendarChangeReasons: 'CalendarChangeReason', Commands: 'CommandName', CommandPrefixes: 'CommandPrefix', StateKeys: 'StateKey', Sounds: 'SoundName' })) {
    const body = swift.match(new RegExp(`enum ${native}: String, CaseIterable \\{([^}]+)\\}`))[1];
    const values = [...body.matchAll(/case [`\w]+ = "([^"]+)"/g)].map(match => match[1]);
    assert.deepEqual(values.sort(), Object.values(protocol[js]).sort(), js);
    assert.equal(new Set(values).size, values.length, native);
  }
});

test('wire status keys are exactly the keys decoded by NativeStatus', () => {
  const web = fs.readFileSync(path.resolve(__dirname, '../../../web/shared/native-status.js'), 'utf8');
  const swift = fs.readFileSync(path.resolve(__dirname, '../../../native/Protocol/BridgeProtocol.swift'), 'utf8');
  const body = swift.slice(swift.indexOf('struct NativeStatus'), swift.indexOf('enum Command {'));
  const decoded = [...body.matchAll(/info\[StateKey\.(\w+)\.rawValue\]/g)].map(match => match[1]);
  const sent = [...web.matchAll(/\[StateKeys\.(\w+)\]:/g)].map(match => match[1]);
  assert.deepEqual(sent.sort(), decoded.sort());
});

 test('saved status announces completion for natural and early endings', () => {
  for (const remaining of [0, 120000]) {
    const status = nativeStatus({active: null, completion: {elapsedMs: 2700000}, elapsed: 0,
      remaining, today: 'Hoy 45 min', settings: {sound: 'silent', volume: 0}, playback: {}, audio: false});
    assert.equal(status.text, '✓ 45 min');
    assert.equal(status.tooltip, 'Sesión guardada · Llevas 45 min · Hoy 45 min');
    assert.equal(status.running, false);
  }
});

const { createNativeBridge } = require('../../../web/shared/native-bridge.js');
test('haptics validate the exact payload and degrade without native support', () => {
  for (const message of [null, [], 'step', {}, {kind: 2}, {kind: 'other'}, {kind: 'step', extra: 1}])
    assert.equal(protocol.validHaptic(message), false);
  assert.equal(protocol.validHaptic(Object.assign(Object.create({kind:'step'}), {other:true})), false);
  for (const kind of ['step', 'detent']) assert.equal(protocol.validHaptic({kind}), true);
  const requests = [];
  const bridge = createNativeBridge({webkit: {messageHandlers: {haptic: {postMessage: m => requests.push(m)}}}});
  bridge.haptic('step'); bridge.haptic('detent'); bridge.haptic('other');
  assert.deepEqual(requests, [{kind: 'step'}, {kind: 'detent'}]);
  assert.doesNotThrow(() => createNativeBridge({}).haptic('step'));
});

test('stopwatch publishes elapsed time and hourly progress for menu and notch', () => {
  const status = nativeStatus({active: {mode: 'stopwatch', phase: 'paused', targetMs: 43200000},
    elapsed: 7501000, remaining: 35699000, today: 'Hoy 2 h',
    settings: {}, playback: {tracks: []}, audio: false});
  assert.equal(status.text, 'Ⅱ 2:05:01'); assert.equal(status.remaining, '2:05:01');
  assert.equal(status.mode, 'stopwatch'); assert.match(status.tooltip, /^Transcurrido 2:05:01/);
  assert.equal(status.progress, 301000 / 3600000);
});
