const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '../../web');
const pure = [
  'shared/format.js',
  'shared/protocol.js',
  'session/session.js',
  'session/duration-dial.js',
  'session/session-actions.js',
  'progress/progress.js',
  'sound/sound.js',
  'sound/youtube-list.js',
  'sound/playback-intent.js',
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

const nativeRoot = path.resolve(__dirname, '../../native');
const nativeFiles = (directory) => fs.readdirSync(path.join(nativeRoot, directory), { recursive: true })
  .filter((file) => file.endsWith('.swift'))
  .map((file) => path.join(directory, file));
const nativeSource = (file) => fs.readFileSync(path.join(nativeRoot, file), 'utf8')
  .replace(/\/\/[^\n]*/g, '');

test('Swift domains never depend on app composition web hosts or verification', () => {
  const outerFiles = ['App', 'Web', 'Verification'].flatMap(nativeFiles);
  const outerTypes = outerFiles.flatMap((file) =>
    [...nativeSource(file).matchAll(/\b(?:class|struct|enum|protocol)\s+(\w+)/g)]
      .map((match) => match[1]));
  for (const file of ['Audio', 'YouTube', 'Calendar', 'State', 'Notch'].flatMap(nativeFiles)) {
    const source = nativeSource(file);
    assert.doesNotMatch(source, /\b(?:AppDelegate|WKWebView|WebKit|CommandLine|fakeURL|saveFake|injectVerification)\b|--verify|verifyLifecycle/, file);
    for (const type of outerTypes) assert.doesNotMatch(source, new RegExp(`\\b${type}\\b`), `${file} depends on ${type}`);
  }
});

test('production Web adapters contain no verification commands and App never evaluates JS', () => {
  for (const file of nativeFiles('App')) {
    assert.doesNotMatch(nativeSource(file), /evaluateJavaScript|callAsyncJavaScript|--verify|verifyLifecycle/, file);
  }
  for (const file of nativeFiles('Web')) {
    assert.doesNotMatch(nativeSource(file), /--verify|verifyLifecycle|VerificationController|injectVerification/, file);
  }
  const looseFiles = fs.readdirSync(nativeRoot).filter((file) => file.endsWith('.swift'));
  assert.deepEqual(looseFiles, [], 'Swift sources live inside a domain folder');
});

test('termination reports persistence failure before acknowledging completion', () => {
  const source = nativeSource('Web/WebBridge.swift');
  const closing = source.slice(source.indexOf('func prepareForTermination'), source.indexOf('func callWeb'));
  assert.doesNotMatch(closing, /try\?/);
  assert.match(closing, /catch\s*\{[\s\S]*storage-result[\s\S]*completion\(\)/);
});


test('native consumers receive decoded requests status and commands', () => {
  for (const file of ['Audio/audio.swift', 'YouTube/youtube.swift']) {
    assert.match(nativeSource(file), /func handle\(_ message: AudioRequest\)/, file);
    assert.doesNotMatch(nativeSource(file), /message\[/, file);
  }
  for (const file of ['StatusBar/StatusBarController.swift', 'Notch/notch.swift']) {
    assert.match(nativeSource(file), /func update\(_ info: NativeStatus\)/, file);
    assert.doesNotMatch(nativeSource(file), /info\[/, file);
  }
  assert.match(nativeSource('Notch/notch.swift'), /let act: \(Command\) -> Void/);
  assert.match(nativeSource('YouTube/youtube.swift'), /func restore\(_ settings: YouTubeRestore\)/);
});

test('YouTube policy uses domain verbs and typed snapshots with two player adapters', () => {
  for (const file of nativeFiles('YouTube')) {
    assert.doesNotMatch(nativeSource(file), /player\.|evaluateJavaScript|sendPlayerCommand|let evaluate:/, file);
  }
  assert.match(nativeSource('YouTube/youtube.swift'), /info: YouTubePlayerSnapshot/);
  assert.doesNotMatch(nativeSource('YouTube/youtube.swift'), /state\.volume!/);
  assert.doesNotMatch(nativeSource('YouTube/YouTubeQueue.swift'), /\[String:\s*Any\]|Timer|DispatchQueue|WebKit|AppKit/);
  assert.match(nativeSource('Web/YouTubePlayer.swift'), /class YouTubePlayer[^\n]*YouTubePlayback/);
  assert.match(nativeSource('Verification/MemoryYouTubePlayer.swift'), /class MemoryYouTubePlayer: YouTubePlayback/);
});


test('web bridge callers use the shared channel and action vocabulary', () => {
  for (const file of fs.readdirSync(root, { recursive: true }).filter(file => file.endsWith('.js'))) {
    const source = fs.readFileSync(path.join(root, file), 'utf8');
    assert.doesNotMatch(source, /bridge\.(?:has|post)\(['"](?:store|status|audio|calendar|haptic)['"]/, file);
    assert.doesNotMatch(source, /(?:requestAudio|changeTrack|calendarRequest)\(['"]/, file);
  }
  assert.match(fs.readFileSync(path.join(root, 'main.js'), 'utf8'), /\? AudioActions\.select : AudioActions\.status/);
});
