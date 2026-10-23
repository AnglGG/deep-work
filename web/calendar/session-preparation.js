import { visibleEvents } from './calendar-selection.js';
import { calendarContext, eventKey, plannedMinutes } from './calendar.js';

// Owns calendar preparation; callers receive values, never mutable planning state.
export function createSessionPreparation({ getSettings, getUpcoming, refreshUpcoming, isActive, clock = () => Date.now() }) {
  const dismissed = new Set();
  let detachedKey = null, preparedKey = null, preparedTitle = '', previousObjective = '';
  let lastContext = null;
  function context() {
    // Live writes remove our planned occurrence from upcoming; reserve the starting layout.
    if (isActive() && lastContext) return lastContext;
    const settings = getSettings();
    const result = calendarContext(visibleEvents(getUpcoming().events || [], settings), {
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
  async function refreshedStart(expected) {
    await refreshUpcoming();
    if (isActive()) return null;
    const current = context().focus;
    if (getUpcoming().status !== 'ready' || !current ||
        ['eventID', 'externalID', 'calendarID', 'title', 'start', 'end', 'notes'].some(key => expected[key] !== current[key])) {
      return { error: 'El evento ha cambiado. Revísalo antes de empezar.' };
    }
    return { plannedEvent: structuredClone(current),
      minutes: durationMinutes() ?? (getSettings().mode === 'stopwatch' ? plannedMinutes(current, clock()) : getSettings().minutes) };
  }
  return { context, durationMinutes, detachDuration, dismiss, objective, requestStart };
}
