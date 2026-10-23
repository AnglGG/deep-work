import { workKind } from '../shared/work-kinds.js';
export const SHORT_PAUSE_MERGE_MS = 60000;
export const STOPWATCH_EXTENSION_MS = 5 * 60000;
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
    checkpointAt: new Date(now).toISOString(),
    segments: [{ start: new Date(now).toISOString(), end: null, elapsedMs: 0,
      provisionalEnd: new Date(now + (isStopwatch(settings) ? STOPWATCH_EXTENSION_MS : settings.minutes * 60000)).toISOString() }],
    since: now,
    startedAt: new Date(now).toISOString(),
    phase: 'running',
    audioPaused: false
  };
}

export function endBlock(active, now) {
  if (!active || active.phase !== 'running') return active;
  const stopped = checkpoint(active, now);
  return {
    ...active,
    ...stopped,
    segments: stopped.segments?.map(segment => segment.end === null
      ? { ...segment, end: new Date(active.since + stopped.elapsedMs - active.elapsedMs).toISOString() } : segment),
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
    since: now,
    ...openSegment(active, now)
  };
}

export function segmentsOf(active) {
  return active.segments || [{ start: active.startedAt,
    end: active.endedAt || new Date(Date.parse(active.startedAt) + active.elapsedMs).toISOString(),
    elapsedMs: active.elapsedMs, calendarEvent: active.calendarEvent,
    calendarTarget: active.calendarTarget, legacyMarker: true }];
}

function openSegment(active, now) {
  const segments = segmentsOf(active).map(s => ({ ...s }));
  const previous = segments.at(-1);
  // Undo finish deliberately starts another segment, even when resumed immediately.
  const merge = !active.segmentBoundary && previous && !previous.removed && now >= Date.parse(previous.end) && now - Date.parse(previous.end) < SHORT_PAUSE_MERGE_MS;
  const segment = merge ? previous : { start: new Date(now).toISOString(), elapsedMs: 0 };
  segment.end = null;
  segment.provisionalEnd = new Date(now + (isStopwatch(active) ? STOPWATCH_EXTENSION_MS : active.targetMs - active.elapsedMs)).toISOString();
  if (!merge) segments.push(segment);
  return { segments, segmentBoundary: false, checkpointAt: new Date(now).toISOString() };
}

export function checkpoint(active, now) {
  const effective = elapsed(active, now);
  return { elapsedMs: effective, since: now, checkpointAt: new Date(now).toISOString(),
    segments: active.segments?.map(segment => segment.end === null
      ? { ...segment, elapsedMs: segment.elapsedMs + effective - active.elapsedMs } : segment) };
}

export function extendSegment(active, now) {
  const segment = active?.segments?.at(-1);
  if (!isStopwatch(active) || active.phase !== 'running' || !segment || now < Date.parse(segment.provisionalEnd)) return false;
  segment.provisionalEnd = new Date(now + STOPWATCH_EXTENSION_MS).toISOString();
  return true;
}

// Old review objects are accepted as frozen elapsed time, never resumed on recovery.
export function complete(active, calendarEnabled, now) {
  const stopped = pause(active, now);
  // A delayed tick must end the safety-capped session at its actual boundary.
  const overrun = active.phase === 'running'
    ? Math.max(0, active.elapsedMs + Math.max(0, now - active.since) - active.targetMs) : 0;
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
