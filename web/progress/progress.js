const STEPS = [25, 45, 60, 90];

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

export function suggestion(sessions) {
  const [last, previous] = sessions;
  if (!last) return null;
  const nearest = (milliseconds) =>
    STEPS.reduce(
      (best, candidate) =>
        Math.abs(candidate * 60000 - milliseconds) < Math.abs(best * 60000 - milliseconds)
          ? candidate
          : best,
      STEPS[0]
    );
  const full = (session) => session.elapsedMs >= session.targetMs * 0.95;
  const step = nearest(last.targetMs);
  const index = STEPS.indexOf(step);
  if (!STEPS.includes(last.targetMs / 60000)) return { minutes: last.targetMs / 60000, reason: '' };
  if (
    full(last) &&
    last.quality === 3 &&
    previous &&
    full(previous) &&
    previous.quality === 3 &&
    previous.targetMs === last.targetMs &&
    index < STEPS.length - 1
  )
    return {
      minutes: STEPS[index + 1],
      reason: `Sube a ${STEPS[index + 1]} min: tus dos últimas de ${step} fueron profundas.`
    };
  if ((last.elapsedMs < last.targetMs * 0.6 || last.quality === 1) && index > 0)
    return {
      minutes: STEPS[index - 1],
      reason: `Consolida en ${STEPS[index - 1]} min: la última se quedó corta.`
    };
  return { minutes: step, reason: '' };
}

export function exportText(sessions, now) {
  return JSON.stringify({ version: 1, exportedAt: new Date(now).toISOString(), sessions }, null, 2);
}

export function recentObjectives(sessions) {
  return [...new Set(sessions.map((session) => session.objective).filter(Boolean))].slice(0, 8);
}
