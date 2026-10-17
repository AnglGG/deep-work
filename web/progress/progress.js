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

export function totals(sessions, activeElapsed, now) {
  const dates = days(now);
  const keys = dates.map(dayKey);
  const amounts = keys.map((key) =>
    sessions
      .filter((session) => dayKey(new Date(session.endedAt)) === key)
      .reduce((total, session) => total + session.elapsedMs, 0)
  );
  amounts[6] += activeElapsed;
  return { dates, keys, amounts, total: amounts.reduce((total, amount) => total + amount, 0) };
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
