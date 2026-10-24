import { visibleEvents } from './calendar-selection.js';
import { calendarContext, eventKey, plannedMinutes, eventWorkKind, eventKind } from './calendar.js';
import { validKind } from '../shared/work-kinds.js';
import { planKey } from './planning.js';

// Owns calendar preparation; callers receive values, never mutable planning state.
export function createSessionPreparation({ getSettings, getUpcoming, refreshUpcoming, isActive, setFreeKind = () => false, overrideEvent = () => {}, getAgenda = getUpcoming, refreshAgenda = refreshUpcoming, getSchedule = getAgenda, refreshSchedule = refreshAgenda, clock = () => Date.now() }) {
  const dismissed = new Set();
  let detachedKey = null, preparedKey = null, preparedTitle = '', previousObjective = '';
  let lastContext = null;
  function context() {
    // Live writes remove our planned occurrence from upcoming; reserve the starting layout.
    if (isActive() && lastContext) return lastContext;
    const settings = getSettings();
    const events = visibleEvents(getUpcoming().events || [], settings).filter(event =>
      !['complete', 'missed'].includes(settings.calendarPlans?.[planKey(event)]?.outcome));
    const result = calendarContext(events, {
      now: clock(), minutes: settings.minutes, mode: settings.mode,
      overrides: settings.calendarOverrides, dismissed, durationKey: detachedKey
    });
    lastContext = { ...result, focusKey: result.focus ? eventKey(result.focus) : null };
    return lastContext;
  }
  function durationMinutes() {
    const focus = context().focus;
    return getSettings().mode !== 'stopwatch' && focus && detachedKey !== eventKey(focus)
      ? plannedMinutes(focus, clock()) : null;
  }
  function detachDuration() { detachedKey = context().focus ? eventKey(context().focus) : null; }
  function kind() {
    const focus = context().focus;
    return focus ? eventWorkKind(focus, getSettings().calendarOverrides) : null;
  }
  function setKind(value) {
    if (isActive() || !validKind(value)) return false;
    const focus = context().focus;
    if (!focus) return setFreeKind(value);
    overrideEvent(focus, value);
    return true;
  }
  function dismiss() { const focus = context().focus; if (focus) dismissed.add(eventKey(focus)); }
  function objective(value) {
    const focus = context().focus;
    if (isActive()) return value;
    if (focus && preparedKey !== eventKey(focus)) {
      if (!preparedKey) previousObjective = value;
      preparedKey = eventKey(focus); preparedTitle = focus.title;
      return focus.title;
    }
    if (focus && preparedTitle !== focus.title) {
      const next = value === preparedTitle ? focus.title : value;
      preparedTitle = focus.title;
      return next;
    }
    if (!focus && preparedKey) {
      preparedKey = null;
      return value === preparedTitle ? previousObjective : value;
    }
    return value;
  }
  function requestStart() {
    const shown = context().focus;
    if (!shown) return isActive() ? null : {};
    // Capture the displayed plan before refresh callbacks can replace its state.
    return refreshedStart(structuredClone(shown));
  }
  async function refreshedStart(expected, fromAgenda = false, fromSchedule = false) {
    await (fromSchedule ? refreshSchedule() : fromAgenda ? refreshAgenda() : refreshUpcoming());
    if (isActive()) return null;
    const source = fromSchedule ? getSchedule() : fromAgenda ? getAgenda() : getUpcoming();
    const current = fromAgenda ? visibleEvents(source.events || [], getSettings()).find(event => eventKey(event) === eventKey(expected) && eventKind(event, getSettings().calendarOverrides)) : context().focus;
    if (source.status !== 'ready' || !current ||
        ['eventID', 'externalID', 'calendarID', 'title', 'start', 'end', 'notes'].some(key => expected[key] !== current[key])) {
      return { error: 'El evento ha cambiado. Revísalo antes de empezar.' };
    }
    return { plannedEvent: structuredClone(current), kind: eventWorkKind(current, getSettings().calendarOverrides),
      minutes: fromAgenda ? plannedMinutes(current, clock()) ?? (fromSchedule ? plannedMinutes(current, Date.parse(current.start)) : null)
        : durationMinutes() ?? (getSettings().mode === 'stopwatch' ? plannedMinutes(current, clock()) : getSettings().minutes) };
  }
  return { context, durationMinutes, detachDuration, kind, setKind, dismiss, objective, requestStart, startRangeEvent: event => isActive() ? null : refreshedStart(structuredClone(event), true, true), startEvent: event => isActive() ? null : refreshedStart(structuredClone(event), true) };
}
