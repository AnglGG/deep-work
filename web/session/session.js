import { workKind } from '../shared/work-kinds.js';
export const STOPWATCH_LIMIT_MS = 12 * 60 * 60 * 1000;
export const isStopwatch = value => value?.mode === 'stopwatch';

export function validDuration(raw) {
  const value = raw.trim();
  const minutes = Number(value);
  return /^\d+$/.test(value) && Number.isInteger(minutes) && minutes >= 1 && minutes <= 1440;
}

export function elapsed(active, now) {
  return active
    ? Math.min(
        active.targetMs,
        active.elapsedMs + (active.phase === 'running' ? Math.max(0, now - active.since) : 0)
      )
    : 0;
}

export function remaining(active, minutes, now) {
  return active ? Math.max(0, active.targetMs - elapsed(active, now)) : minutes * 60000;
}

export function start(settings, objective, id, now) {
  return {
    id,
    objective,
    kind: workKind(settings.kind).id,
    mode: isStopwatch(settings) ? 'stopwatch' : 'timer',
    targetMs: isStopwatch(settings) ? STOPWATCH_LIMIT_MS : settings.minutes * 60000,
    elapsedMs: 0,
    since: now,
    startedAt: new Date(now).toISOString(),
    phase: 'running',
    audioPaused: false
  };
}

export function endBlock(active, now) {
  if (!active || active.phase !== 'running') return active;
  return {
    ...active,
    elapsedMs: elapsed(active, now),
    since: null
  };
}

export function pause(active, now) {
  if (!active || active.phase !== 'running') return active;
  return { ...endBlock(active, now), phase: 'paused' };
}

export function resume(active, now) {
  if (!active || active.phase !== 'paused') return active;
  return {
    ...active,
    phase: 'running',
    since: now
  };
}

// Old review objects are accepted as frozen elapsed time, never resumed on recovery.
export function complete(active, calendarEnabled, now) {
  const stopped = pause(active, now);
  // A delayed tick must end the safety-capped session at its actual boundary.
  const overrun = isStopwatch(active) && active.phase === 'running'
    ? Math.max(0, active.elapsedMs + Math.max(0, now - active.since) - STOPWATCH_LIMIT_MS) : 0;
  return {
    ...stopped,
    kind: workKind(stopped.kind).id,
    phase: 'finished',
    since: null,
    endedAt: active.endedAt || new Date(now - overrun).toISOString(),
    result: (active.reviewDraft ?? active.result ?? '').trim(),
    ...(calendarEnabled ? { calendarPending: true } : {})
  };
}
