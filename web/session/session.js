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
    targetMs: settings.minutes * 60000,
    elapsedMs: 0,
    since: now,
    startedAt: new Date(now).toISOString(),
    phase: 'running',
    interruptions: 0,
    longestBlockMs: 0,
    blockStartedAt: now,
    blockBaseMs: 0,
    audioPaused: false
  };
}

export function endBlock(active, now) {
  if (!active || active.phase !== 'running') return active;
  return {
    ...active,
    longestBlockMs: Math.max(
      active.longestBlockMs || 0,
      Math.min(active.targetMs - active.blockBaseMs, Math.max(0, now - active.blockStartedAt))
    ),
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
    since: now,
    blockStartedAt: now,
    blockBaseMs: active.elapsedMs
  };
}

export function distraction(active) {
  return active?.phase === 'running'
    ? { ...active, interruptions: active.interruptions + 1 }
    : active;
}

export function finish(active, now) {
  if (!active || active.phase === 'review') return active;
  return { ...endBlock(active, now), phase: 'review' };
}

export function continueWorking(active, draft) {
  if (!active || active.phase !== 'review' || active.elapsedMs >= active.targetMs) return active;
  return { ...active, reviewDraft: draft, phase: 'paused', since: null };
}

export function review(active, quality, result, calendarEnabled, now) {
  return {
    ...active,
    endedAt: new Date(now).toISOString(),
    quality,
    result: result.trim(),
    ...(calendarEnabled ? { calendarPending: true } : {})
  };
}
