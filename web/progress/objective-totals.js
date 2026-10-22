import { emptyKindAmounts, workKind } from '../shared/work-kinds.js';
export const objectivePeriods = ['today', 'week', 'month'];

// Saved work belongs to its local end date, matching the seven-day chart.
export function objectiveTotals(sessions, period, now) {
  const end = new Date(now);
  end.setHours(24, 0, 0, 0);
  const start = new Date(end);
  start.setDate(start.getDate() - ({ today: 1, week: 7, month: 30 }[period] || 7));
  const groups = new Map();
  for (const session of sessions) {
    const endedAt = new Date(session.endedAt).getTime();
    if (!(endedAt >= start.getTime() && endedAt < end.getTime()) ||
        !Number.isFinite(session.elapsedMs) || session.elapsedMs <= 0) continue;
    const name = (session.objective || '').trim().replace(/\s+/gu, ' ');
    const key = name.toLocaleLowerCase('es');
    const group = groups.get(key) || { name: name || 'Sin objetivo', elapsedMs: 0, byKind: emptyKindAmounts() };
    group.elapsedMs += session.elapsedMs;
    group.byKind[workKind(session.kind).id] += session.elapsedMs;
    groups.set(key, group);
  }
  const rows = [...groups.values()].sort((a, b) => b.elapsedMs - a.elapsedMs || a.name.localeCompare(b.name, 'es'));
  const total = rows.reduce((sum, row) => sum + row.elapsedMs, 0);
  return { total, rows: rows.map(row => ({ ...row, percent: row.elapsedMs / total * 100 })) };
}

export function objectiveDuration(ms) {
  if (ms <= 0) return '0 min';
  if (ms < 60000) return ms < 1000 ? 'menos de 1 s' : `${Math.round(ms / 1000)} s`;
  const minutes = Math.floor(ms / 60000);
  return minutes >= 60 ? `${Math.floor(minutes / 60)} h${minutes % 60 ? ` ${minutes % 60} min` : ''}` : `${minutes} min`;
}
