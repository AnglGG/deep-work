import { $ } from '../shared/dom.js';
import { eventKind } from './calendar.js';
export function createCalendarView({ state, getOptions, getUpcoming, refresh }) {
  function renderCalendar() {
    $('calendar-enabled').checked = Boolean(state.settings.calendarEnabled);
    const select = $('calendar-choice');
    select.replaceChildren(...getOptions().map(calendar => Object.assign(document.createElement('option'), {
      value: calendar.id, textContent: `${calendar.title} · ${calendar.source}`
    })));
    select.value = state.settings.calendarID || '';
    select.disabled = !state.settings.calendarEnabled || !getOptions().length;
    $('calendar-selection').hidden = !state.settings.calendarEnabled;
    const entries = (getUpcoming().events || []).filter(event =>
      event.calendarID === state.settings.calendarID && eventKind(event, state.settings.calendarOverrides));
    $('event-overrides').replaceChildren(...entries.map(event => {
      const row = document.createElement('label'), select = document.createElement('select'), title = document.createElement('span');
      title.textContent = event.title; title.title = event.title;
      select.setAttribute('aria-label', 'Tratar ' + event.title + ' como');
      for (const [value, text] of [['focus', 'Tratar como foco'], ['meeting', 'Tratar como reunión']]) {
        select.append(Object.assign(document.createElement('option'), { value, textContent: text }));
      }
      select.value = eventKind(event, state.settings.calendarOverrides);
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
      refresh();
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
