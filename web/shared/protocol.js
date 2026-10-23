// Wire vocabulary shared by callers; JSON values and persisted keys stay unchanged.
export const Channels = Object.freeze({
  store: 'store',
  status: 'status',
  audio: 'audio',
  calendar: 'calendar',
  haptic: 'haptic',
  appearance: 'appearance'
});
export const HapticKinds = Object.freeze({ step: 'step', detent: 'detent' });
export function validHaptic(message) {
  return Boolean(message && typeof message === 'object' && !Array.isArray(message)
    && Object.keys(message).length === 1 && Object.hasOwn(message, 'kind')
    && Object.values(HapticKinds).includes(message.kind));
}
export const AudioActions = Object.freeze({
  status: 'status',
  play: 'play',
  pause: 'pause',
  stop: 'stop',
  volume: 'volume',
  select: 'select',
  next: 'next',
  previous: 'previous',
  changePlaylist: 'changePlaylist',
  cancelPlaylist: 'cancelPlaylist',
  shuffleMode: 'shuffleMode',
  connect: 'connect',
  import: 'import'
});
export const CalendarChangeReasons = Object.freeze({ storeChanged: 'storeChanged', foreground: 'foreground' });
export const CalendarActions = Object.freeze({
  saveSegment: 'saveSegment',
  deleteSegment: 'deleteSegment',
  configure: 'configure',
  save: 'save',
  delete: 'delete',
  exists: 'exists',
  upcoming: 'upcoming',
  moveOccurrence: 'moveOccurrence',
  createOccurrence: 'createOccurrence',
  updateOccurrence: 'updateOccurrence',
  deleteOccurrence: 'deleteOccurrence',
  undoOccurrence: 'undoOccurrence'
});
export const Commands = Object.freeze({
  open: 'open',
  toggle: 'toggle',
  sound: 'sound',
  finish: 'finish',
  next: 'next',
  previous: 'previous'
});
export const CommandPrefixes = Object.freeze({
  sound: 'sound:',
  track: 'track:',
  musicTrack: 'music-track:',
  volume: 'volume:'
});
export const StateKeys = Object.freeze({
  text: 'text',
  tooltip: 'tooltip',
  running: 'running',
  phase: 'phase',
  remaining: 'remaining',
  progress: 'progress',
  objective: 'objective',
  audio: 'audio',
  worked: 'worked',
  sound: 'sound',
  volume: 'volume',
  trackName: 'trackName',
  tracks: 'tracks',
  trackID: 'trackID',
  audioError: 'audioError',
  action: 'action',
  playlistURL: 'playlistURL',
  sessionID: 'sessionID',
  requestId: 'requestId',
  managedOnly: 'managedOnly',
  playing: 'playing',
  connected: 'connected',
  engine: 'engine',
  currentTime: 'currentTime',
  duration: 'duration',
  videoID: 'videoID',
  videoURL: 'videoURL',
  error: 'error',
  needsPermission: 'needsPermission',
  playlistIndex: 'playlistIndex',
  resumeTime: 'resumeTime',
  shuffle: 'shuffle',
  webViewAlive: 'webViewAlive',
  loadAttempts: 'loadAttempts',
  playerState: 'playerState',
  visibility: 'visibility',
  muted: 'muted',
  youtubeIndex: 'youtubeIndex',
  youtubeTime: 'youtubeTime',
  youtubeShuffle: 'youtubeShuffle',
  playlistID: 'playlistID',
  bag: 'bag',
  cursor: 'cursor',
  currentID: 'currentID',
  lastPlayedID: 'lastPlayedID',
  history: 'history',
  needsNext: 'needsNext',
  youtubeShuffleEnabled: 'youtubeShuffleEnabled',
  playlistTitle: 'playlistTitle',
  playlistLoading: 'playlistLoading',
  playlistError: 'playlistError',
  youtubeURL: 'youtubeURL',
  settings: 'settings',
  version: 'version',
  sessions: 'sessions',
  active: 'active',
  calendarDeletions: 'calendarDeletions',
  mode: 'mode',
  appearance: 'appearance',
  minutes: 'minutes',
  pauseSound: 'pauseSound',
  dailyGoalMin: 'dailyGoalMin',
  calendarEnabled: 'calendarEnabled',
  calendarID: 'calendarID',
  calendarVisibleIDs: 'calendarVisibleIDs',
  numberOfLoops: 'numberOfLoops',
  outputMuted: 'outputMuted',
  outputGain: 'outputGain',
  id: 'id',
  title: 'title',
  artist: 'artist',
  license: 'license',
  source: 'source'
});
export const Sounds = Object.freeze({
  white: 'white',
  pink: 'pink',
  brown: 'brown',
  music: 'music',
  youtube: 'youtube',
  silent: 'silent'
});
