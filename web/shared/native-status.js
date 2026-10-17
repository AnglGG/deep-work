import { StateKeys } from './protocol.js';
import { hm, clockText } from './format.js';
export function nativeStatus({
  active: activeSession,
  completion,
  elapsed,
  remaining,
  today,
  settings,
  playback,
  audio
}) {
  const worked = hm(completion?.elapsedMs ?? elapsed),
    clock = clockText(remaining),
    finished = Boolean(completion);
  return {
    [StateKeys.text]: finished ? `✓ ${worked}` : activeSession ? (activeSession.phase === 'running' ? clock : `Ⅱ ${clock}`) : '◒',
    [StateKeys.tooltip]: finished
      ? `Sesión guardada · Llevas ${worked} · ${today}`
      : activeSession
      ? `Quedan ${clock} · Llevas ${worked} · ${today}${activeSession.phase === 'paused' ? ' · En pausa' : ''}`
      : `Deep Work · ${today}`,
    [StateKeys.running]: activeSession?.phase === 'running',
    [StateKeys.phase]: finished ? 'finished' : activeSession?.phase || 'ready',
    [StateKeys.remaining]: clock,
    [StateKeys.progress]: activeSession ? Math.min(1, elapsed / activeSession.targetMs) : 0,
    [StateKeys.objective]: activeSession?.objective || 'Deep work',
    [StateKeys.audio]: audio,
    [StateKeys.worked]: worked,
    [StateKeys.sound]: settings.sound,
    [StateKeys.volume]: settings.volume,
    [StateKeys.trackName]: playback.trackName,
    [StateKeys.tracks]: playback.tracks,
    [StateKeys.trackID]: settings.trackID,
    [StateKeys.audioError]: Boolean(playback.error)
  };
}
