import { $ } from '../shared/dom.js';
export function createCalendarView({ state, getOptions }) {
  function renderCalendar() {
    $('calendar-enabled').checked = Boolean(state.settings.calendarEnabled);
    const select = $('calendar-choice');
    select.replaceChildren(
      ...getOptions().map((calendar) =>
        Object.assign(document.createElement('option'), {
          value: calendar.id,
          textContent: `${calendar.title} · ${calendar.source}`
        })
      )
    );
    select.value = state.settings.calendarID || '';
    select.disabled = !state.settings.calendarEnabled || !getOptions().length;
    $('calendar-selection').hidden = !state.settings.calendarEnabled;
  }

  function calendarNotice(message) {
    // Calendar failures must preserve the eight-second Undo action.
    let text = $('calendar-notice');
    if (!text) {
      text = document.createElement('span');
      text.id = 'calendar-notice';
      $('storage-status').append(text);
    }
    text.textContent = ' ' + message;
  }
  function clearFailureNotice() {
    if ($('calendar-notice')?.textContent.includes('No se pudo')) $('calendar-notice').remove();
  }

  function bind({ enableCalendar, persist }) {
    $('calendar-enabled').addEventListener('change', enableCalendar);
    $('calendar-choice').addEventListener('change', () => {
      state.settings.calendarID = $('calendar-choice').value;
      persist();
    });
  }

  return { bind, renderCalendar, calendarNotice, clearFailureNotice };
}
