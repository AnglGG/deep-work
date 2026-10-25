const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '../../../web');

test('library stylesheet stays inside its panel and is loaded after shared styles', () => {
  const css = fs.readFileSync(path.join(root, 'sound/youtube-library.css'), 'utf8')
    .replace(/\/\*[\s\S]*?\*\//g, '');
  assert.doesNotMatch(css, /@(?:import|font-face|keyframes)|:root|:has\([^)]*#youtube-panel/);
  const rules = [...css.matchAll(/([^{}]+)\{[^{}]*\}/g)];
  assert.ok(rules.length > 0);
  for (const [, selectors] of rules) for (const selector of selectors.split(','))
    assert.match(selector.trim(), /^#youtube-panel(?:\s|[.:\[]|$)/, selector);
  const html = fs.readFileSync(path.join(root, 'index.html'), 'utf8');
  assert.ok(html.indexOf('href="style.css"') < html.indexOf('href="sound/youtube-library.css"'));
});
const pure = [
  'shared/format.js',
  'shared/work-kinds.js',
  'shared/protocol.js',
  'session/session.js',
  'session/duration-dial.js',
  'session/session-actions.js',
  'progress/progress.js',
  'progress/objective-totals.js',
  'progress/progress-actions.js',
  'state/access.js',
  'sound/sound.js',
  'sound/youtube-list.js',
  'sound/youtube-library.js',
  'sound/playback-intent.js',
  'calendar/calendar.js',
  'calendar/calendar-selection.js',
  'calendar/calendar-ledger.js',
  'calendar/session-preparation.js',
  'calendar/schedule.js',
  'calendar/schedule-controller.js',
  'calendar/planning.js',
  'session/segment-actions.js'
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

test('session rules actions and clock view accept preparation values without importing calendar policy', () => {
  for (const file of ['session/session.js', 'session/session-actions.js', 'session/session-view.js', 'session/duration-dial.js']) {
    const source = fs.readFileSync(path.join(root, file), 'utf8');
    assert.doesNotMatch(source, /from\s+['"][^'"]*calendar\//, file);
  }
});

test('only native-bridge accesses webkit and views never import adapters', () => {
  for (const file of fs
    .readdirSync(root, { recursive: true })
    .filter((file) => file.endsWith('.js') && !file.split(path.sep).includes('tests'))) {
    const source = fs.readFileSync(path.join(root, file), 'utf8');
    if (file !== 'shared/native-bridge.js') assert.doesNotMatch(source, /\.webkit\b/, file);
    if (file.endsWith('-view.js'))
      assert.doesNotMatch(source, /from\s+['"][^'"]*(?:-client|-player|native-bridge)/, file);
  }
});

const nativeRoot = path.resolve(__dirname, '../../../native');
const nativeFiles = (directory) => fs.readdirSync(path.join(nativeRoot, directory), { recursive: true })
  .filter((file) => file.endsWith('.swift') && !file.split(path.sep).includes('tests'))
  .map((file) => path.join(directory, file));
const nativeSource = (file) => fs.readFileSync(path.join(nativeRoot, file), 'utf8')
  .replace(/\/\/[^\n]*/g, '');

test('Swift domains never depend on app composition web hosts or verification', () => {
  const outerFiles = ['App', 'Web', 'Verification'].flatMap(nativeFiles);
  const outerTypes = outerFiles.flatMap((file) =>
    [...nativeSource(file).matchAll(/\b(?:class|struct|enum|protocol)\s+(\w+)/g)]
      .map((match) => match[1]));
  for (const file of ['Audio', 'YouTube', 'Calendar', 'State', 'Notch', 'StatusBar', 'Playback'].flatMap(nativeFiles)) {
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
  const looseFiles = fs.readdirSync(nativeRoot).filter((file) => file.endsWith('.swift') && !file.split(path.sep).includes('tests'));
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
  for (const file of fs.readdirSync(root, { recursive: true }).filter(file => file.endsWith('.js') && !file.split(path.sep).includes('tests'))) {
    const source = fs.readFileSync(path.join(root, file), 'utf8');
    assert.doesNotMatch(source, /bridge\.(?:has|post)\(['"](?:store|status|audio|calendar|haptic)['"]/, file);
    assert.doesNotMatch(source, /(?:requestAudio|changeTrack|calendarRequest)\(['"]/, file);
  }
  assert.match(fs.readFileSync(path.join(root, 'main.js'), 'utf8'), /\? AudioActions\.select : AudioActions\.status/);
});


test('web dependencies stay within their feature or shared contracts and have no cycles', () => {
  const files = fs.readdirSync(root, { recursive: true }).filter(file => file.endsWith('.js') && !file.split(path.sep).includes('tests'));
  const edges = new Map();
  const migrations = new Set(['sound/sound.js', 'sound/youtube-list.js']);
  for (const file of files) {
    const source = fs.readFileSync(path.join(root, file), 'utf8');
    const dependencies = [...source.matchAll(/from\s+['"]([^'"]+)['"]/g)].map(([, dependency]) => {
      const target = path.relative(root, path.resolve(root, path.dirname(file), dependency));
      assert.ok(files.includes(target), `${file}: missing ${target}`);
      const owner = file.split('/')[0], destination = target.split('/')[0];
      assert.ok(file === 'main.js' || owner === destination || destination === 'shared' ||
        (file === 'state/store.js' && migrations.has(target)), `${file} crosses feature boundary to ${target}`);
      return target;
    });
    edges.set(file, dependencies);
  }
  function visit(file, ancestors) {
    assert.ok(!ancestors.includes(file), `dependency cycle: ${[...ancestors, file].join(' -> ')}`);
    for (const dependency of edges.get(file)) visit(dependency, [...ancestors, file]);
  }
  for (const file of files) visit(file, []);
});

test('views cannot write persisted state and composition supplies scoped capabilities', () => {
  for (const file of fs.readdirSync(root, { recursive: true }).filter(file => file.endsWith('-view.js'))) {
    const source = fs.readFileSync(path.join(root, file), 'utf8');
    assert.doesNotMatch(source, /state(?:\??\.[\w]+|\[[^\]]+\])+\s*(?:=(?!=|>)|\+=|-=|\+\+|--)/, file);
    assert.doesNotMatch(source, /state\.(?:sessions|calendarDeletions)\.(?:push|pop|splice|shift|unshift|sort|reverse)\(/, file);
    assert.doesNotMatch(source, /Object\.assign\(state|delete\s+state\./, file);
  }
  const main = fs.readFileSync(path.join(root, 'main.js'), 'utf8');
  for (const [factory, scope] of [['createSessionActions', 'session'], ['createProgressActions', 'progress'],
    ['createSoundPlayer', 'sound'], ['createCalendarClient', 'calendar']]) {
    assert.match(main, new RegExp(factory + '\\(\\{\\s*state: access\\.' + scope));
  }
  assert.doesNotMatch(fs.readFileSync(path.join(root, 'calendar/calendar-client.js'), 'utf8'), /state\.(?:sessions|calendarDeletions)/);
});

test('native provider coordination belongs to Playback and engines remain independent', () => {
  assert.doesNotMatch(nativeSource('Web/WebBridge.swift'), /LocalAudioController|YouTubeAudioController|usingYouTube/);
  assert.match(nativeSource('Web/WebBridge.swift'), /playback\.handle\(request\)/);
  for (const file of nativeFiles('Audio')) assert.doesNotMatch(nativeSource(file), /YouTubeAudioController|PlaybackCoordinator/, file);
  for (const file of nativeFiles('YouTube')) assert.doesNotMatch(nativeSource(file), /LocalAudioController|PlaybackCoordinator/, file);
});


test('feature views leave rendering other features to the shared composition', () => {
  const progress = fs.readFileSync(path.join(root, 'progress/progress-view.js'), 'utf8');
  assert.doesNotMatch(progress, /renderCalendar|calendar-client|calendar-view/);
  const session = fs.readFileSync(path.join(root, 'session/session-view.js'), 'utf8');
  assert.doesNotMatch(session, /renderMusic|renderYouTube|renderSound|renderProgress|recentObjectives/);
  const main = fs.readFileSync(path.join(root, 'main.js'), 'utf8');
  assert.match(main, /function renderProgress\(\)\s*\{\s*renderCalendar\(\);\s*progressView\.renderProgress\(\)/);
});


test('App owns recurring pulses in poll/tick order and restarts before each loaded verification', () => {
  const app = nativeSource('App/AppDelegate.swift');
  const bridge = nativeSource('Web/WebBridge.swift');
  assert.doesNotMatch(bridge, /Timer|startClock|clockTimer/);
  assert.match(app, /runtimeClock = RuntimeClock \{ \[weak self\][\s\S]*?self\.playback\.poll\(\)\s+self\.bridge\.tickIfRunning\(\)/);
  assert.match(app, /bridge\.onLoaded = \{[\s\S]*?self\.runtimeClock\.start\(\)\s+self\.verification\?\.run\(/);
  assert.match(app, /bridge\.onStatus = \{ \[weak self\] info in\s+self\?\.runtimeClock\?\.updateActivity\(running: info\.phase == "running", audioPlaying: info\.audio\)/);
  assert.match(app, /func finishTermination\(\) \{\s+runtimeClock\.stop\(\)\s+youtube\.destroy\(\)/);
  assert.match(bridge, /didFinish navigation: WKNavigation!\) \{\s+onLoaded\?\(\)\s+\}/);
  assert.match(bridge, /func tickIfRunning\(\) \{\s+guard phase == "running" else \{ return \}\s+tick\(\)\s+\}/);
  assert.match(bridge, /func tick\(\) \{\s+webView\.evaluateJavaScript\("window\.deepWork\?\.tick\(\)"/);
});
