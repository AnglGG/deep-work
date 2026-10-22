import { workKinds, workKind } from '../shared/work-kinds.js';
export function dayKey(date) {
  return `${date.getFullYear()}-${date.getMonth() + 1}-${date.getDate()}`;
}

export function days(now) {
  return Array.from({ length: 7 }, (_, index) => {
    const date = new Date(now);
    date.setHours(0, 0, 0, 0);
    date.setDate(date.getDate() - 6 + index);
    return date;
  });
}

export function totals(sessions, activeElapsed, now, activeKind = 'deep') {
  const dates = days(now), keys = dates.map(dayKey);
  const byKind = Object.fromEntries(workKinds.map(kind => [kind.id, { amounts: keys.map(() => 0), total: 0 }]));
  for (const session of sessions) {
    const index = keys.indexOf(dayKey(new Date(session.endedAt)));
    if (index < 0 || !Number.isFinite(session.elapsedMs) || session.elapsedMs <= 0) continue;
    byKind[workKind(session.kind).id].amounts[index] += session.elapsedMs;
  }
  byKind[workKind(activeKind).id].amounts[6] += activeElapsed;
  for (const kind of workKinds) byKind[kind.id].total = byKind[kind.id].amounts.reduce((sum, ms) => sum + ms, 0);
  const amounts = keys.map((_, index) => workKinds.reduce((sum, kind) => sum + byKind[kind.id].amounts[index], 0));
  return { dates, keys, amounts, total: amounts.reduce((sum, ms) => sum + ms, 0), byKind };
}

export function goalText(settings) {
  const minutes = settings.dailyGoalMin;
  return minutes % 60 ? `${Math.floor(minutes / 60)} h ${minutes % 60}` : `${minutes / 60} h`;
}

export function exportText(sessions, now) {
  return JSON.stringify({ version: 1, exportedAt: new Date(now).toISOString(), sessions }, null, 2);
}

export function recentObjectives(sessions) {
  return [...new Set(sessions.map((session) => session.objective).filter(Boolean))].slice(0, 8);
}
