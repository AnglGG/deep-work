const { test } = require('node:test');
const assert = require('node:assert/strict');
const { parseYouTubeSource, addYouTubeSources } = require('../../../web/sound/youtube-list.js');
const { createYouTubeLibrary } = require('../../../web/sound/youtube-library.js');
const { createStore, loadState } = require('../../../web/state/store.js');
const { createStateAccess } = require('../../../web/state/access.js');
const video = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';
const list = 'https://www.youtube.com/playlist?list=PL1234567890';

test('video URLs and YouTube Music canonicalize while a list keeps the whole playlist', () => {
  for (const url of [video, 'https://youtu.be/dQw4w9WgXcQ?si=x', 'https://music.youtube.com/watch?v=dQw4w9WgXcQ'])
    assert.deepEqual(parseYouTubeSource(url), { id: 'video:dQw4w9WgXcQ', type: 'video', url: video });
  assert.equal(parseYouTubeSource('https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=PL1234567890').url, list);
  for (const bad of ['https://youtu.be/abc', 'https://evil.test/watch?v=dQw4w9WgXcQ',
    video + '&v=abcdefghijk', video + '&list=invalid', 'javascript:alert(1)', 'https://u@youtu.be/dQw4w9WgXcQ'])
    assert.equal(parseYouTubeSource(bad), null, bad);
});
test('batch paste counts invalid and duplicate entries across whitespace and existing items', () => {
  const first = addYouTubeSources([], `${video}\n${list} https://youtu.be/dQw4w9WgXcQ bad`, '2026-10-22T00:00:00Z');
  assert.equal(first.added, 2); assert.equal(first.invalid, 1); assert.equal(first.duplicates, 1);
  assert.equal(first.items[1].type, 'list'); assert.equal(first.items[0].date, '2026-10-22T00:00:00Z');
  assert.equal(addYouTubeSources(first.items, video).duplicates, 1);
  assert.equal(addYouTubeSources(first.items, ' ').items.length, 2);
});
test('migration preserves legacy music track and playlist; explicit empty library stays empty', () => {
  const settings = loadState({ settings: { sound: 'music', trackID: 'imported-track', youtubeURL: list } }, () => null).settings;
  assert.equal(settings.trackID, 'imported-track'); assert.equal(settings.youtubeLibrary[0].url, list);
  assert.equal(settings.youtubeLibrary[0].date, '1970-01-01T00:00:00.000Z');
  assert.deepEqual(loadState({ settings: { youtubeLibrary: [] } }, () => null).settings.youtubeLibrary, []);
  const invalid = loadState({ settings: { youtubeLibrary: [null, { url: 'invalid' }, { url: video }, { url: video }] } }, () => null);
  assert.equal(invalid.settings.youtubeLibrary.length, 1);
});
test('library actions persist through the real store and scoped state; metadata respects a custom name', () => {
  let saved, undo;
  const storage = { getItem: () => saved, setItem: (_, value) => { saved = value; } };
  const store = createStore({ nativeState: { settings: { youtubeLibrary: [] } }, storage, bridge: { has: () => false }, notify() {} });
  const requests = [];
  const library = createYouTubeLibrary({ state: createStateAccess(store.state).sound, persist: store.persist,
    requestAudio: (...args) => requests.push(args), offerUndo: (_, action) => { undo = action; }, refresh() {} });
  library.add(video + ' ' + list);
  library.metadata({ engine: 'youtube', connected: true, playlistURL: video, trackName: 'Real title' });
  assert.equal(store.state.settings.youtubeLibrary[0].title, 'Real title');
  library.rename('video:dQw4w9WgXcQ', 'Mi canción');
  library.metadata({ engine: 'youtube', connected: true, playlistURL: video, trackName: 'Changed metadata' });
  library.select('video:dQw4w9WgXcQ');
  assert.equal(requests[0][1].playlistURL, video);
  library.remove('video:dQw4w9WgXcQ'); library.add('https://youtu.be/abcdefghijk'); undo();
  store.state.settings.youtubeURL = video; store.persist();
  const restored = createStore({ storage, bridge: { has: () => false }, notify() {} }).state.settings;
  assert.equal(restored.youtubeURL, video); assert.equal(restored.youtubeLibrary.length, 3);
  assert.equal(restored.youtubeLibrary[0].title, 'Mi canción'); assert.equal(restored.youtubeLibrary[0].renamed, true);
});

test('Shorts canonicalize on supported YouTube hosts and deduplicate against watch links', () => {
  for (const host of ['youtube.com', 'www.youtube.com', 'm.youtube.com']) {
    for (const query of ['', '?si=xyz']) {
      assert.deepEqual(parseYouTubeSource(`https://${host}/shorts/dQw4w9WgXcQ${query}`),
        { id: 'video:dQw4w9WgXcQ', type: 'video', url: video });
    }
  }
  const result = addYouTubeSources([], `${video} https://youtube.com/shorts/dQw4w9WgXcQ?si=xyz`);
  assert.equal(result.added, 1); assert.equal(result.duplicates, 1); assert.equal(result.invalid, 0);
  assert.equal(addYouTubeSources(result.items, 'https://m.youtube.com/shorts/dQw4w9WgXcQ').duplicates, 1);
  for (const url of ['https://youtube.com/shorts/short', 'https://youtube.com/shorts/dQw4w9WgXcQ/extra',
    'https://youtube.com.evil/shorts/dQw4w9WgXcQ', 'http://youtube.com/shorts/dQw4w9WgXcQ'])
    assert.equal(parseYouTubeSource(url), null, url);
});
