const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { createStore, loadState } = require('../../../web/state/store.js');
const playlistURL = 'https://www.youtube.com/playlist?list=PLvTv1sBOFIoBibm2iAEN9dAg8erjl6FHe';
const { createPlaybackIntent } = require('../../../web/sound/playback-intent.js');

function replay(snapshots) {
  const directory = fs.mkdtempSync(require('node:os').tmpdir() + '/deepwork-front2-');
  const destination = directory + '/state.json';
  let writes = 0, bytes = 0, changes = 0;
  const store = createStore({ nativeState: { settings: { sound: 'youtube', youtubeURL: playlistURL,
    youtubeIndex: 0, youtubeTime: 0, youtubeShuffle: { bag: ['a', 'b'], cursor: 1 } } },
    storage: { getItem() { return null; } }, notify() { assert.fail('storage failure'); },
    bridge: { has: () => true, post(channel, serialized) {
      fs.writeFileSync(destination, serialized);
      writes++; bytes += fs.statSync(destination).size;
      store.storageResult(false);
    } }
  });
  try {
    const player = createPlaybackIntent({ state: store.state,
      engine: { reportsPlayback: true, isPlaying: () => false, request() {} },
      persist: store.persist, notify() {}, setAudioPaused() {}, onChange() { changes++; }
    });
    for (const snapshot of snapshots) player.audioStatus(snapshot);
    if (writes) {
      const restored = loadState(JSON.parse(fs.readFileSync(destination, 'utf8')), () => null);
      assert.equal(restored.settings.youtubeTime, store.state.settings.youtubeTime);
      assert.deepEqual(restored.settings.youtubeShuffle, store.state.settings.youtubeShuffle);
    }
    return { state: store.state, writes, bytes, changes };
  } finally { fs.rmSync(directory, { recursive: true }); }
}

test('identical YouTube replies do not persist; every changed restore position and queue does', () => {
  const status = { engine: 'youtube', playlistURL, playlistIndex: 0, resumeTime: 0,
    shuffle: { bag: ['a', 'b'], cursor: 1 } };
  const result = replay(Array.from({ length: 12 }, () => structuredClone(status)));
  console.log('front2 identical:', JSON.stringify({ writes: result.writes, bytes: result.bytes }));
  assert.equal(result.writes, 0);
  assert.equal(replay([{ ...status, shuffle: { cursor: 1, bag: ['a', 'b'] } }]).writes, 0);
  const changed = replay([status, { ...status, resumeTime: 0.5 },
    { ...status, resumeTime: 1 }, { ...status, resumeTime: 1, shuffle: { bag: ['b', 'a'], cursor: 1 } }]);
  assert.equal(changed.writes, 3);
  assert.equal(changed.state.settings.youtubeTime, 1);
  assert.deepEqual(changed.state.settings.youtubeShuffle.bag, ['b', 'a']);
});

if (process.env.FRONT2_SNAPSHOTS) test('replay isolated native poll publications through playback intent', () => {
  const phases = JSON.parse(fs.readFileSync(process.env.FRONT2_SNAPSHOTS, 'utf8'));
  const metrics = phases.map(({ phase, polls, publications, snapshots }) => {
    const { writes, bytes, changes } = replay(snapshots);
    return { phase, polls, publications, writes, bytes, changes };
  });
  console.log('front2 native replay:', JSON.stringify(metrics));
});
