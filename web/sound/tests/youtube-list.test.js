const { test } = require('node:test');
const assert = require('node:assert/strict');
const { parseYouTubeList, DEFAULT_YOUTUBE_URL } = require('../../../web/sound/youtube-list.js');
const { loadState } = require('../../../web/state/store.js');

test('playlist URLs accept watch, short links and tracking without retaining a video or tracking', () => {
  const id = 'PLvTv1sBOFIoBibm2iAEN9dAg8erjl6FHe';
  for (const value of [DEFAULT_YOUTUBE_URL, `https://youtube.com/watch?v=abc&list=${id}&si=track`,
    `https://youtu.be/abc?si=track&list=${id}`, ` https://m.youtube.com/playlist?list=${id}&index=7 `])
    assert.equal(parseYouTubeList(value), DEFAULT_YOUTUBE_URL);
});
test('playlist parser rejects missing or ambiguous lists, untrusted hosts, credentials and schemes', () => {
  for (const value of ['', 'broken', 'https://youtube.com/watch?v=abc', 'https://youtu.be/abc',
    'http://youtube.com/playlist?list=PL1234567890', 'https://youtube.com.evil/playlist?list=PL1234567890',
    'https://youtube.com@evil.com/playlist?list=PL1234567890', 'https://a@youtube.com/playlist?list=PL1234567890',
    'https://youtube.com/playlist?list=short', 'https://youtube.com/playlist?list=PL1234567890&list=PL9999999999',
    'https://youtube.com/playlist?list=PL123456789%20', 'https://youtube.com/channel?list=PL1234567890',
    'javascript:alert(1)', 'https://youtube.com:8080/playlist?list=PL1234567890']) assert.equal(parseYouTubeList(value), null, value);
});
test('old state defaults to shuffle; explicit off survives restoration', () => {
  assert.equal(loadState({ settings: {} }, () => null).settings.youtubeShuffleEnabled, true);
  assert.equal(loadState({ settings: { youtubeShuffleEnabled: false } }, () => null).settings.youtubeShuffleEnabled, false);
});
