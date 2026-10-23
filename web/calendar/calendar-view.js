import { $ } from '../shared/dom.js';
import { visibleCalendarIDs, visibleEvents, calendarSyncText } from './calendar-selection.js';
import { eventWorkKind } from './calendar.js';
export function createCalendarView({ state, getOptions, getUpcoming, refresh }) {
  function renderCalendar() {
    $('calendar-enabled').checked = Boolean(state.settings.calendarEnabled);
    const select = $('calendar-choice');
    const writable = getOptions().filter(calendar => calendar.writable !== 'false');
    if (select.dataset.options !== JSON.stringify(writable)) {
      select.dataset.options = JSON.stringify(writable);
      select.replaceChildren(...writable.map(calendar => Object.assign(document.createElement('option'), {
        value: calendar.id, textContent: `${calendar.title} · ${calendar.source}`
      })));
    }
    select.value = state.settings.calendarID || '';
    let destination = $('schedule-destination');
    if (!destination) { destination = document.createElement('p'); destination.id = 'schedule-destination'; $('calendar-visible').before(destination); }
    destination.hidden = !state.settings.calendarEnabled;
    destination.textContent = 'Eventos nuevos → ' + (writable.find(calendar => calendar.id === state.settings.calendarID)?.title || 'Destino no disponible');
    select.disabled = !state.settings.calendarEnabled || !writable.length;
    $('calendar-selection').hidden = !state.settings.calendarEnabled;
    const upcoming = getUpcoming();
    $('calendar-sync-status').textContent = calendarSyncText(upcoming);
    $('upcoming-refresh').disabled = upcoming.status === 'loading';
    $('calendar-visible').hidden = !state.settings.calendarEnabled;
    const visible = visibleCalendarIDs(state.settings), choices = $('calendar-visible-choices');
    const options = [...getOptions(), ...visible.filter(id => !getOptions().some(calendar => calendar.id === id))
      .map(id => ({id, title: 'No disponible', source: id}))];
    const signature = JSON.stringify(options);
    if (choices.dataset.options !== signature) {
      choices.dataset.options = signature;
      choices.replaceChildren(...options.map(calendar => {
        const label = document.createElement('label'), input = document.createElement('input'), title = document.createElement('span');
        input.type = 'checkbox'; input.value = calendar.id; input.checked = visible.includes(calendar.id);
        input.addEventListener('change', () => bindings.selectVisibleCalendar(calendar.id, input.checked));
        title.textContent = `${calendar.title} · ${calendar.source}`;
        label.append(input, title); return label;
      }));
    }
    // Toggling visibility updates controls in place, preserving keyboard focus.
    for (const input of choices.querySelectorAll('input')) input.checked = visible.includes(input.value);
    const entries = visibleEvents(upcoming.events || [], state.settings).filter(event => !event.allDay && !event.cancelled && !event.declined);
    const overrides = $('event-overrides'), overrideSignature = JSON.stringify([entries, state.settings.calendarOverrides]);
    if (overrides.dataset.events === overrideSignature) return;
    overrides.dataset.events = overrideSignature;
    $('event-overrides').replaceChildren(...entries.map(event => {
      const row = document.createElement('label'), select = document.createElement('select'), title = document.createElement('span');
      title.textContent = event.title; title.title = event.title;
      select.setAttribute('aria-label', 'Tratar ' + event.title + ' como');
      for (const [value, text] of [['deep', 'Profundo'], ['shallow', 'Superficial'], ['hidden', 'Ocultar en Deep Work']]) {
        select.append(Object.assign(document.createElement('option'), { value, textContent: text }));
      }
      select.value = eventWorkKind(event, state.settings.calendarOverrides);
      select.addEventListener('change', () => {
        bindings.overrideEvent(event, select.value);
      });
      row.append(title, select); return row;
    }));
  }
  function calendarNotice(message) {
    let text = $('calendar-notice');
    if (!text) { text = document.createElement('span'); text.id = 'calendar-notice'; $('storage-status').append(text); }
    text.textContent = ' ' + message;
  }
  function clearFailureNotice() {
    if ($('calendar-notice')?.textContent.includes('No se pudo')) $('calendar-notice').remove();
  }
  let bindings;
  function bind(options) {
    bindings = options;
    $('upcoming-refresh').addEventListener('click', async () => {
      await (getUpcoming().status === 'off' ? options.connectCalendar() : options.refreshUpcoming());
      if (getUpcoming().status === 'error') calendarNotice('No se pudo consultar Calendario: ' + getUpcoming().error);
      if (!state.active) refresh();
    });
    $('calendar-enabled').addEventListener('change', options.enableCalendar);
    $('calendar-choice').addEventListener('change', () => {
      options.selectCalendar($('calendar-choice').value);
    });
    document.addEventListener('pointerdown', event => { if (!$('app-menu').contains(event.target)) $('app-menu').open = false; });
    $('app-menu').addEventListener('keydown', event => { if (event.key === 'Escape') { $('app-menu').open = false; $('app-menu').querySelector('summary').focus(); } });
  }
  return { bind, renderCalendar, calendarNotice, clearFailureNotice };
}
