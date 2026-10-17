import {$} from '../shared/dom.js';
export function createCalendarView({state,getOptions}) {
function renderCalendar(){
  $('calendar-enabled').checked=Boolean(state.settings.calendarEnabled);
  const select=$('calendar-choice');
  select.replaceChildren(...getOptions().map(c=>Object.assign(document.createElement('option'),{value:c.id,textContent:`${c.title} · ${c.source}`})));
  select.value=state.settings.calendarID||'';
  select.disabled=!state.settings.calendarEnabled||!getOptions().length;
  $('calendar-selection').hidden=!state.settings.calendarEnabled;
}

function calendarNotice(message){
  // Calendar failures must preserve the eight-second Undo action.
  let text=$('calendar-notice');if(!text){text=document.createElement('span');text.id='calendar-notice';$('storage-status').append(text);}
  text.textContent=' '+message;
}
function clearFailureNotice() {
  if ($('calendar-notice')?.textContent.includes('No se pudo')) $('calendar-notice').remove();
}

return {renderCalendar,calendarNotice,clearFailureNotice};
}
