import { eventWorkKind } from './calendar.js';

export const outcomeLabels = { complete: 'Completado', partial: 'Parcial', missed: 'No hecho' };
// Provider external IDs survive local CalDAV ID changes; a series needs an occurrence date.
export function planKey(event) {
  return JSON.stringify([event.calendarID, event.externalID || event.eventID,
    event.recurrent ? event.originalStart || event.start : '']);
}
const copy = value => JSON.parse(JSON.stringify(value));
const valid = event => event?.eventID && event.calendarID && !event.allDay && !event.cancelled && !event.declined
  && Number.isFinite(Date.parse(event.start)) && Date.parse(event.end) > Date.parse(event.start);
const same = (a, b) => ['title', 'start', 'end'].every(key => a[key] === b[key]);

// Calendar owns local commitments/results, never session time or external event fields.
export function createDayPlanning({ state, getRecords, getActive, persist, changed, clock = () => Date.now() }) {
  let busy = false, confirmed = null;
  const metadata = () => busy ? confirmed || {} : state.settings.calendarPlans || {};
  function entries(events, range) {
    const plans = new Map(), records = [...(getActive() ? [getActive()] : []), ...getRecords()];
    for (const event of events.filter(event => !event.segment && valid(event)))
      plans.set(planKey(event), { event, current: event, records: [] });
    for (const value of Object.values(metadata())) if (valid(value?.event) && !plans.has(planKey(value.event)))
      plans.set(planKey(value.event), { event: value.event, current: null, records: [] });
    // The first recorded plan remains the comparison baseline even after an external move.
    for (const record of [...records].reverse()) if (valid(record.plannedEvent)) {
      const key = planKey(record.plannedEvent), existing = plans.get(key);
      if (!existing) plans.set(key, { event: record.plannedEvent, current: null, records: [record] });
      else {
        if (!existing.records.length) existing.event = record.plannedEvent;
        existing.records.push(record);
      }
    }
    const visible = new Set(state.settings.calendarVisibleIDs || [state.settings.calendarID]);
    return [...plans].flatMap(([key, plan]) => {
      if (!visible.has(plan.event.calendarID) || eventWorkKind(plan.event, state.settings.calendarOverrides) === 'hidden'
        || Date.parse(plan.event.end) <= Date.parse(range.start) || Date.parse(plan.event.start) >= Date.parse(range.end)) return [];
      const saved = metadata()[key] || {};
      return [{ ...plan, key, priority: saved.priority === true, expectation: saved.expectation || '',
        outcome: Object.hasOwn(outcomeLabels, saved.outcome) ? saved.outcome : null,
        changedExternally: Boolean(plan.current && !same(plan.event, plan.current)),
        elapsedMs: plan.records.reduce((sum, record) => sum + (record.elapsedMs || 0), 0) }];
    }).sort((a, b) => Date.parse(a.event.start) - Date.parse(b.event.start));
  }
  async function update(event, fields) {
    if (busy) return { error: 'Espera al guardado anterior.' };
    if (!valid(event)) return { error: 'Este bloque no permite registrar un resultado.' };
    if (fields.outcome !== undefined && fields.outcome !== null && !Object.hasOwn(outcomeLabels, fields.outcome))
      return { error: 'Elige Completado, Parcial o No hecho.' };
    if (fields.expectation !== undefined && (typeof fields.expectation !== 'string' || fields.expectation.trim().length > 180))
      return { error: 'Describe el resultado en un máximo de 180 caracteres.' };
    const previous = state.settings.calendarPlans, key = planKey(event), before = metadata()[key] || {};
    confirmed = previous; busy = true;
    const next = { event: copy(event), ...copy(before) };
    if (fields.priority !== undefined) next.priority = fields.priority === true;
    if (fields.expectation !== undefined) next.expectation = fields.expectation.trim();
    if (fields.outcome !== undefined) { next.outcome = fields.outcome; next.reviewedAt = new Date(clock()).toISOString(); }
    state.settings.calendarPlans = { ...metadata(), [key]: next };
    changed();
    let saved = false;
    try { saved = (await persist()) !== false; } catch { /* Preserve the old commitment on failure. */ }
    if (!saved) state.settings.calendarPlans = previous;
    busy = false; confirmed = null; changed();
    return saved ? { changed: before.outcome !== next.outcome, outcome: next.outcome } : { error: 'No se ha podido guardar el resultado. Reintenta.' };
  }
  return { entries, update, isBusy: () => busy };
}
