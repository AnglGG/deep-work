import { $ } from '../shared/dom.js';
import { agendaEvents, eventWorkKind, eventKey } from './calendar.js';
import { calendarSyncText } from './calendar-selection.js';

// Query is owned by the calendar client; this view keeps only disclosure/focus state.
export function createAgendaView({ state, getAgenda, getSyncStatus, readRange, startEvent, overrideEvent }) {
  let signature = '';
  function render() {
    const query = getAgenda(), entries = agendaEvents(query.events || [], state.settings);
    const status = getSyncStatus() || calendarSyncText(query);
    $('agenda-sync').textContent = status;
    $('agenda-sync').hidden = !state.settings.calendarEnabled && !getSyncStatus()?.includes('Conflicto');
    $('agenda').hidden = !state.settings.calendarEnabled;
    $('agenda-refresh').disabled = query.status === 'loading';
    $('agenda-summary').textContent = entries.length ? `Agenda · ${entries[0].title}` : 'Agenda · hoy y mañana';
    $('agenda-summary').title = 'Agenda de hoy y mañana (⌘J)';
    $('agenda-active').hidden = !state.active;
    const next = JSON.stringify([entries, state.settings.calendarOverrides, Boolean(state.active), query.status]);
    if (next === signature) return;
    signature = next;
    const focused = document.activeElement?.dataset.agendaKey, control = document.activeElement?.dataset.control;
    const list = $('agenda-list'); list.replaceChildren();
    const tomorrow = new Date(); tomorrow.setHours(0,0,0,0); tomorrow.setDate(tomorrow.getDate()+1);
    for (const day of ['Hoy', 'Mañana']) {
      const heading = document.createElement('h3'); heading.textContent = day;
      const group = document.createElement('section'), items = document.createElement('ul');
      items.setAttribute('aria-label', day); group.append(heading, items); list.append(group);
      const events = entries.filter(event => (Date.parse(event.start) < +tomorrow ? 'Hoy' : 'Mañana') === day);
      if (!events.length) { const empty = document.createElement('p'); empty.textContent = query.status === 'loading' ? 'Consultando…' : 'No hay más bloques'; group.append(empty); }
      for (const event of events) {
        const row = document.createElement('li'), title = document.createElement('span'), time = document.createElement('span');
        row.dataset.kind = eventWorkKind(event, state.settings.calendarOverrides);
        const format = value => new Date(value).toLocaleTimeString('es', {hour:'2-digit',minute:'2-digit'});
        time.className = 'agenda-time'; time.textContent = `${format(event.start)}–${format(event.end)}`;
        title.className = 'agenda-title'; title.textContent = event.title; title.title = `${event.title} · ${event.calendarTitle || event.calendarID}`;
        const kind = document.createElement('select'); kind.setAttribute('aria-label', `Clasificar la serie ${event.title}`);
        for (const [value, text] of [['deep','Profundo'],['shallow','Superficial'],['hidden','Ocultar en Deep Work']]) kind.append(Object.assign(document.createElement('option'), {value, textContent:text}));
        kind.value = eventWorkKind(event, state.settings.calendarOverrides); kind.disabled = Boolean(state.active);
        const start = document.createElement('button'); start.type = 'button'; start.textContent = 'Empezar este bloque';
        start.setAttribute('aria-label', `${time.textContent} · ${event.title} · Empezar este bloque`);
        start.disabled = Boolean(state.active) || query.status !== 'ready';
        for (const [node, name] of [[kind,'kind'],[start,'start']]) { node.dataset.agendaKey = eventKey(event); node.dataset.control = name; }
        kind.addEventListener('change', () => { overrideEvent(event, kind.value); $('agenda-summary').focus({preventScroll:true}); });
        start.addEventListener('click', async () => { await startEvent(event); });
        row.append(time, title, kind, start); items.append(row);
      }
    }
    if (focused) [...list.querySelectorAll('[data-agenda-key]')].find(node => node.dataset.agendaKey === focused && node.dataset.control === control)?.focus({preventScroll:true});
  }
  function bind() {
    $('agenda-summary').addEventListener('click', () => { if (!$('agenda').open) void readRange(); });
    $('agenda-refresh').addEventListener('click', () => void readRange());
    $('agenda').addEventListener('keydown', event => { if (event.key === 'Escape') { $('agenda').open = false; $('agenda-summary').focus(); } });
    document.addEventListener('keydown', event => { if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 'j') { event.preventDefault(); $('agenda').open = !$('agenda').open; if ($('agenda').open) void readRange(); $('agenda-summary').focus(); } });
  }
  return { render, bind };
}
