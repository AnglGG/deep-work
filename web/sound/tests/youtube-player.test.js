const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

// Execute the actual adapter poll script against the external IFrame boundary.
const source = fs.readFileSync(path.resolve(__dirname, '../../../native/Web/YouTubePlayer.swift'), 'utf8');
const poll = source.slice(source.indexOf('    func poll('), source.indexOf('    /// Available only'));
const script = poll.match(/"""([\s\S]*?)"""/)[1];
function iframe(single, state = 2, ready = true) {
  const calls = [];
  const values = { getVideoData: { video_id: 'video-a', title: 'Track A' }, getPlayerState: state,
    getCurrentTime: 42, getDuration: 180, getPlaylist: ['video-a', 'video-b'],
    getPlaylistIndex: 1, getVolume: 23, isMuted: false };
  const player = Object.fromEntries(Object.entries(values).map(([name, value]) => [name, () => { calls.push(name); return value; }]));
  const context = vm.createContext({ window: { ready }, player, playerError: 100, playerEnded: true,
    document: { visibilityState: 'hidden' } });
  return { calls, context, poll: () => JSON.parse(JSON.stringify(vm.runInContext(
    script.replaceAll('\\(singleVideoID != nil)', String(single)), context))) };
}

for (const state of [1, 2]) test(`single-video polls avoid discarded playlist queries in state ${state}`, () => {
  const adapter = iframe(true, state);
  const snapshot = adapter.poll();
  // Swift supplies the selected single ID and index, as before this optimization.
  assert.match(poll, /info\?\.playlist = \[id\]; info\?\.playlistIndex = 0/);
  Object.assign(snapshot, { playlist: ['video-a'], playlistIndex: 0 });
  assert.deepEqual(snapshot, { ready: true, playerState: state, currentTime: 42, duration: 180,
    playlist: ['video-a'], ended: true, playlistIndex: 0, volume: 23, muted: false,
    trackName: 'Track A', videoID: 'video-a', playerError: 100, visibility: 'hidden' });
  for (let n = 1; n < 120; n++) adapter.poll();
  assert.equal(adapter.calls.filter(name => name === 'getPlaylist' || name === 'getPlaylistIndex').length, 0);
  assert.equal(adapter.calls.length, 720);
  assert.equal(adapter.context.playerError, 0);
  assert.equal(adapter.context.playerEnded, false);
});

test('playlist polls retain live list and index, and consume transient errors/end only once', () => {
  const adapter = iframe(false);
  const first = adapter.poll();
  assert.deepEqual(first.playlist, ['video-a', 'video-b']);
  assert.equal(first.playlistIndex, 1);
  assert.equal(first.playerError, 100);
  assert.equal(first.ended, true);
  assert.equal(adapter.calls.length, 8);
  adapter.context.player.getPlaylist = () => ['video-c'];
  adapter.context.player.getPlaylistIndex = () => 0;
  const next = adapter.poll();
  assert.deepEqual(next.playlist, ['video-c']);
  assert.equal(next.playlistIndex, 0);
  assert.equal(next.playerError, 0);
  assert.equal(next.ended, false);
});

test('not-ready polls do not query the IFrame or consume transient events', () => {
  const adapter = iframe(true, 2, false);
  assert.deepEqual(adapter.poll(), { ready: false });
  assert.equal(adapter.calls.length, 0);
  assert.equal(adapter.context.playerError, 100);
  assert.equal(adapter.context.playerEnded, true);
});
