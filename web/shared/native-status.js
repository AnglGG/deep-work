import { hm, clockText } from './format.js';
export function nativeStatus({
  active: activeSession,
  elapsed,
  remaining,
  today,
  settings,
  playback,
  audio
}) {
  const worked = hm(elapsed),
    clock = clockText(remaining);
  return {
    text: activeSession ? (activeSession.phase === 'running' ? clock : `Ⅱ ${clock}`) : '◒',
    tooltip: activeSession
      ? `Quedan ${clock} · Llevas ${worked} · ${today}${activeSession.phase === 'paused' ? ' · En pausa' : ''}`
      : `Deep Work · ${today}`,
    running: activeSession?.phase === 'running',
    phase: activeSession?.phase || 'ready',
    remaining: clock,
    progress: activeSession ? Math.min(1, elapsed / activeSession.targetMs) : 0,
    objective: activeSession?.objective || 'Deep work',
    interruptions: activeSession?.interruptions || 0,
    audio: audio,
    worked,
    sound: settings.sound,
    volume: settings.volume,
    trackName: playback.trackName,
    tracks: playback.tracks,
    trackID: settings.trackID,
    audioError: Boolean(playback.error)
  };
}
