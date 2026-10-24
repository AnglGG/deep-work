import { $ } from '../shared/dom.js';
import { scheduleEvents, readOnlyReason, movedFields, mutationReason, selectedInterval } from './schedule.js';
import { outcomeLabels, planKey } from './planning.js';
import { eventWorkKind } from './calendar.js';
import { recordFormat } from '../shared/format.js';

const localValue = value => { const date = new Date(value); return new Date(+date - date.getTimezoneOffset() * 60000).toISOString().slice(0,16); };
const isoValue = value => new Date(value).toISOString();
const time = value => new Date(value).toLocaleTimeString('es', { hour:'2-digit', minute:'2-digit' });
const dayLabel = date => new Date(date).toLocaleDateString('es', { weekday:'short', day:'numeric', month:'short' });
export function createScheduleView({ state, controller, getQuery, getSyncStatus, getConflicts, resolveSyncConflict, overrideEvent, startEvent, notify, getPlans, onSelectEvent }) {
  let signature = '', selected = null, returnKey = null, dragging = null, scrollRange = '', pendingDelete = false;
  let draft = null, editingDraft = null, nowMarker = null, nowMinute = '';
  const announce = text => { $('schedule-announcement').textContent = text; };
  function closeEditor() { if ($('event-editor').matches(':popover-open')) $('event-editor').hidePopover(); }
  async function resultOf(promise, success = 'Edición guardada. Puedes deshacer con ⌘Z.') {
    const result = await promise;
    if (result?.error) { announce(result.error); $('event-feedback').textContent = result.error; }
    else { closeEditor(); announce(success); }
    render(); return result;
  }
  function openEditor(event = null, fields = event) {
    selected = event; returnKey = event?.occurrenceKey || null; pendingDelete = false;
    const reason = event ? readOnlyReason(event) : '', readOnly = Boolean(reason);
    $('event-heading').textContent = event ? 'Editar bloque' : 'Nuevo bloque';
    $('event-reason').textContent = reason || (event?.changedExternally ? 'El plan original se conserva. Calendar ha cambiado; cualquier edición deberá resolver su versión actual.' : event?.segment ? 'Este tramo pertenece a la sesión. Al ampliar no se añaden minutos efectivos.' : event?.recurrent ? 'Edita solo esta ocurrencia. Los cambios de serie y el borrado se hacen en Calendario de macOS.' : 'Solo se editará el evento propio, sin invitados.');
    $('event-title').value = fields?.title || '';
    $('event-start').value = localValue(fields?.start || new Date());
    $('event-end').value = localValue(fields?.end || new Date(Date.now()+3600000));
    for (const id of ['event-title','event-start','event-end','event-save']) $(id).disabled = readOnly;
    $('event-delete').hidden = !event || readOnly || Boolean(mutationReason(event, { deleting:true }));
    $('event-delete-confirm').hidden = true;
    $('event-save').hidden = readOnly;
    $('event-scope-label').hidden = !event?.recurrent;
    $('event-scope').value = 'thisEvent';
    $('event-scope').disabled = true;
    $('event-kind-label').hidden = !event || event.segment;
    $('event-kind').value = event?.kind || 'deep';
    $('event-start-block').hidden = !event || event.segment;
    $('event-start-block').disabled = Boolean(state.active) || event?.kind === 'hidden' || event?.localPlan || getQuery().status !== 'ready';
    $('event-feedback').textContent = state.active && !event?.segment ? 'Termina la sesión actual para empezar otro bloque.' : '';
    onSelectEvent(event || { segment: true });
    if (event) clearDraft();
    editorRange();
    $('event-editor').showPopover();
    (readOnly ? $('event-close') : $('event-title')).focus({ preventScroll:true });
  }
  function editOrAsk(event, fields) {
    if (event.recurrent) { openEditor(event, fields); announce('Solo se editará esta ocurrencia.'); }
    else void resultOf(controller.mutate(event, fields));
  }
  function render() {
    if ($('calendar-view').hidden) { cancelDrag(); clearDraft(); return; }
    updateNow();
    const snapshot = controller.snapshot(), query = getQuery();
    $('schedule-title').textContent = snapshot.mode === 'week'
      ? `${dayLabel(snapshot.range.start)} – ${dayLabel(new Date(Date.parse(snapshot.range.end)-1))}` : dayLabel(snapshot.range.start);
    $('schedule-modes').hidden = !snapshot.wide;
    for (const node of $('schedule-modes').querySelectorAll('button')) node.setAttribute('aria-pressed', String(node.dataset.mode === snapshot.mode));
    $('schedule-undo').disabled = !snapshot.canUndo || snapshot.busy;
    $('schedule-refresh').disabled = query.status === 'loading';
    $('schedule-new').disabled = !state.settings.calendarEnabled || snapshot.busy || query.status !== 'ready';
    $('schedule-status').textContent = query.status === 'off' ? 'Activa Guardar en Calendario en Historial para consultar y crear bloques.'
      : query.status === 'error' ? query.error : query.status === 'loading' ? 'Actualizando Calendario…' : getSyncStatus() || 'Calendario actualizado';
    const conflict = snapshot.conflict, syncConflicts = getConflicts();
    $('schedule-conflict').hidden = !conflict && !syncConflicts.length;
    $('schedule-conflict-message').textContent = conflict?.message || (syncConflicts[0] ? `${syncConflicts[0].title} · ${syncConflicts[0].message}` : '');
    const plans = getPlans(), source = scheduleEvents(query, state), actual = source.filter(event => event.segment);
    const represented = new Set(plans.map(plan => plan.key));
    const events = [...plans.map(plan => ({ ...plan.event, kind: eventWorkKind(plan.event, state.settings.calendarOverrides),
      ...(plan.current ? { ownedWithoutGuests: plan.current.ownedWithoutGuests, hasOtherAttendees: plan.current.hasOtherAttendees, editable: plan.current.editable } : {}),
      localPlan: !plan.current, outcome: plan.outcome, changedExternally: plan.changedExternally })),
      ...source.filter(event => !event.segment && !represented.has(planKey(event))),
      ...actual.map(event => ({ ...event, outcome: plans.find(plan => plan.records.some(record => record.id === event.sessionID))?.outcome }))]
      .sort((a, b) => Date.parse(a.start) - Date.parse(b.start));
    const next = JSON.stringify([events, snapshot.range, snapshot.mode, query.status]);
    if (dragging && dragging.range !== snapshot.range.start) cancelDrag();
    if (dragging) return; // Keep the pointer's list stable during a source refresh.
    if (next === signature) return;
    signature = next;
    const focusKey = document.activeElement?.dataset.occurrenceKey;
    const days = $('schedule-days'); days.replaceChildren(); days.dataset.mode = snapshot.mode;
    $('schedule-scroll').dataset.comparison = String(snapshot.mode === 'day');
    const rangeStart = new Date(snapshot.range.start), rangeEnd = Date.parse(snapshot.range.end);
    let count = 0;
    for (let date = new Date(rangeStart); +date < rangeEnd; date.setDate(date.getDate()+1)) {
      const day = new Date(date), end = new Date(day); end.setDate(end.getDate()+1);
      const section = document.createElement('section'), heading = document.createElement('h3'), list = document.createElement('ul');
      heading.textContent = day.toLocaleDateString('es', { weekday:'short', day:'numeric' });
      section.className = 'schedule-day'; section.dataset.date = day.toISOString();
      heading.id = `schedule-day-${count++}`; list.setAttribute('aria-labelledby', heading.id); list.className = 'schedule-events';
      const entries = events.filter(event => Date.parse(event.start) < +end && Date.parse(event.end) > +day);
      // Greedy lanes, with a shared width for each connected overlap cluster.
      const layouts = [];
      const groups = snapshot.mode === 'day' ? [entries.filter(event => !event.segment), entries.filter(event => event.segment)] : [entries];
      for (const [groupIndex, group] of groups.entries()) {
        let cluster = [], clusterEnd = 0;
        function finishCluster() {
          if (!cluster.length) return;
          const lanes = [];
          for (const event of cluster) {
            let lane = lanes.findIndex(end => end <= Date.parse(event.start)); if (lane < 0) lane = lanes.length;
            lanes[lane] = Date.parse(event.end); layouts.push({ event, lane, cluster, groupIndex });
          }
          cluster.columns = lanes.length; cluster = [];
        }
        for (const event of group) {
          if (Date.parse(event.start) >= clusterEnd) finishCluster();
          cluster.push(event); clusterEnd = Math.max(clusterEnd, Date.parse(event.end));
        }
        finishCluster();
      }
      for (const { event, lane, cluster, groupIndex } of layouts) {
        const row = document.createElement('li'), button = document.createElement('button');
        const start = new Date(Math.max(+day, Date.parse(event.start))), finish = new Date(Math.min(+end, Date.parse(event.end)));
        const minute = date => date.getHours()*60 + date.getMinutes();
        row.style.top = `${minute(start)/60*64}px`;
        const height = Math.max(28, (+finish - +start)/3600000*64);
        row.style.height = `${height}px`; row.dataset.density = height < 36 ? 'minimal' : height < 55 ? 'compact' : 'normal';
        const columns = snapshot.mode === 'day' ? 2 : 1;
        row.style.left = `calc(${(groupIndex + lane/cluster.columns)*100/columns}% + 2px)`;
        row.style.width = `calc(${100/cluster.columns/columns}% - 4px)`;
        row.dataset.kind = event.kind; row.dataset.open = String(Boolean(event.open)); row.dataset.readonly = String(Boolean(readOnlyReason(event)));
        row.dataset.actual = String(Boolean(event.segment)); row.dataset.outcome = event.outcome || '';
        button.type = 'button'; button.dataset.occurrenceKey = event.occurrenceKey;
        const label = `${time(event.start)}–${time(event.end)} · ${event.title} · ${event.kind === 'shallow' ? 'Superficial' : event.kind === 'hidden' ? 'Oculto en Deep Work' : 'Profundo'}${event.segment ? ` · Tramo ${event.segmentIndex+1}` : ''} · Calendario ${event.calendarTitle || event.calendarID}`;
        const external = event.changedExternally ? ' · Cambio en Calendar; se muestra el plan original' : '';
        const effective = event.segment && !event.open ? ` · ${recordFormat(event.elapsedMs || 0)} efectivos` : '';
        button.setAttribute('aria-label', `${event.segment ? 'Realizado' : 'Previsto'} · ${label}${effective}${event.outcome ? ' · '+outcomeLabels[event.outcome] : ''}${external}. ${readOnlyReason(event) || 'Intro para editar. Opción y flechas para mover 15 minutos; con Mayúsculas para estirar.'}`);
        button.title = `${label}${effective}${external}${readOnlyReason(event) ? '\n'+readOnlyReason(event) : ''}`;
        const clock = document.createElement('span'), title = document.createElement('strong'); clock.textContent = event.allDay ? 'Todo el día' : `${time(event.start)}–${time(event.end)}`;
        title.textContent = event.segment && !event.calendarAccepted ? event.open ? 'En curso' : `${recordFormat(event.elapsedMs || 0)} efectivos` : event.title;
        button.append(clock, title);
        if (event.changedExternally) { const changed = document.createElement('span'); changed.textContent = 'Cambio en Calendar'; button.append(changed); }
        if (event.segment) { const tag = document.createElement('span'); tag.textContent = `${event.calendarAccepted ? '' : event.title+' · '}Tramo ${event.segmentIndex+1}${event.open ? ' · en curso' : ''}`; button.append(tag); }
        if (event.outcome === 'complete') {
          const check = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
          check.setAttribute('viewBox','0 0 20 20'); check.setAttribute('class','planning-check'); check.setAttribute('aria-hidden','true');
          check.innerHTML = '<path d="m3 10 5 5 9-10"/>'; button.append(check);
        }
        button.addEventListener('click', () => { if (!button.dataset.dragged) openEditor(event); });
        button.addEventListener('keydown', key => {
          if (key.altKey && ['ArrowUp','ArrowDown'].includes(key.key) && !readOnlyReason(event)) {
            key.preventDefault(); editOrAsk(event, movedFields(event, key.key === 'ArrowUp' ? -15 : 15, key.shiftKey));
          } else if (['Backspace','Delete'].includes(key.key) && !readOnlyReason(event)) {
            key.preventDefault(); openEditor(event); requestDelete();
          }
        });
        button.addEventListener('pointerdown', pointer => beginDrag(pointer, event, list, button, 'move'));
        row.append(button);
        if (!readOnlyReason(event)) for (const edge of ['start','end']) {
          const handle = document.createElement('span'); handle.className = `event-handle ${edge}`; handle.setAttribute('aria-hidden','true');
          handle.addEventListener('pointerdown', pointer => beginDrag(pointer, event, list, button, edge)); row.append(handle);
        }
        list.append(row);
      }
      list.addEventListener('pointerdown', pointer => { if (pointer.target === list) beginDrag(pointer, null, list, list, 'create'); });
      list.addEventListener('pointermove', pointer => {
        if (pointer.target === list && !dragging) list.style.cursor = creationArea(list, pointer.clientX) ? 'crosshair' : 'default';
      });
      section.append(heading);
      if (snapshot.mode === 'day') {
        const labels = document.createElement('div'); labels.className = 'schedule-column-labels';
        for (const text of ['Previsto', 'Realizado']) { const span = document.createElement('span'); span.textContent = text; labels.append(span); }
        section.append(labels);
      }
      section.append(list); days.append(section);
    }
    $('schedule-empty').hidden = query.status !== 'ready' || events.some(event => Date.parse(event.end) > Date.parse(snapshot.range.start) && Date.parse(event.start) < rangeEnd);
    updateNow();
    if (!$('calendar-view').hidden && (scrollRange !== snapshot.range.start || !scrollRange)) {
      scrollRange = snapshot.range.start;
      const now = new Date(), today = [...days.children].some(day => new Date(day.dataset.date).toDateString() === now.toDateString());
      $('schedule-scroll').scrollTop = today ? Math.max(0, (now.getHours()+now.getMinutes()/60-1)*64) : 64*8;
    }
    if (focusKey) [...days.querySelectorAll('button')].find(node => node.dataset.occurrenceKey === focusKey)?.focus({preventScroll:true});
    if (editingDraft && $('event-editor').matches(':popover-open')) showDraft(editingDraft);
  }
  function updateNow() {
    const now = new Date(), minute = `${now.toDateString()}:${now.getHours()}:${now.getMinutes()}`;
    if (minute === nowMinute && nowMarker?.isConnected) return;
    nowMinute = minute;
    const day = [...$('schedule-days').children].find(day => new Date(day.dataset.date).toDateString() === now.toDateString());
    if (!day) { nowMarker?.remove(); nowMarker = null; return; }
    if (!nowMarker) {
      nowMarker = document.createElement('li'); nowMarker.className = 'schedule-now';
      nowMarker.append(document.createElement('span'));
    }
    const list = day.querySelector('ul'); if (nowMarker.parentElement !== list) list.append(nowMarker);
    nowMarker.dataset.nearStart = String(now.getHours() === 0 && now.getMinutes() < 25);
    nowMarker.style.top = `${(now.getHours()+now.getMinutes()/60)*64}px`;
    nowMarker.firstElementChild.textContent = `Ahora · ${time(now)}`;
  }
  function creationArea(list, x) { return controller.snapshot().mode !== 'day' || x < list.getBoundingClientRect().left + list.getBoundingClientRect().width / 2; }
  function pointMinute(list, y) { return (y - list.getBoundingClientRect().top) / 64 * 60; }
  function newFields(list, y) {
    return selectedInterval(list.parentElement.dataset.date, pointMinute(list, y));
  }
  function clearDraft() { draft?.remove(); draft = null; editingDraft = null; }
  function showDraft(fields, event = null) {
    const start = new Date(fields.start), end = new Date(fields.end);
    const day = [...$('schedule-days').children].find(node => {
      const from = new Date(node.dataset.date), to = new Date(from); to.setDate(to.getDate()+1);
      return +start >= +from && +start < +to;
    });
    if (!day || !(+end > +start)) { draft?.remove(); draft = null; return; }
    const list = day.querySelector('ul'), midnight = new Date(day.dataset.date), next = new Date(midnight); next.setDate(next.getDate()+1);
    if (!draft) {
      draft = document.createElement('li'); draft.className = 'schedule-selection'; draft.setAttribute('aria-hidden','true');
      const label = document.createElement('span'); label.className = 'schedule-selection-label'; draft.append(label);
    }
    if (draft.parentElement !== list) list.append(draft);
    const height = (+new Date(Math.min(+end,+next)) - +start) / 3600000 * 64;
    draft.style.top = `${(start.getHours()*60 + start.getMinutes())/60*64}px`; draft.style.height = `${height}px`;
    const comparison = controller.snapshot().mode === 'day';
    draft.style.left = comparison && event?.segment ? 'calc(50% + 2px)' : '2px';
    draft.style.width = comparison ? 'calc(50% - 4px)' : 'calc(100% - 4px)';
    draft.dataset.short = String(height < 45);
    draft.firstElementChild.textContent = `${time(fields.start)}–${time(fields.end)} · ${recordFormat(+end - +start)}`;
  }
  function editorRange() {
    const start = Date.parse($('event-start').value), end = Date.parse($('event-end').value);
    if (!Number.isFinite(start) || !(end > start)) {
      $('event-range').textContent = 'Elige un inicio y un final posterior.';
      if (!selected) clearDraft();
      return;
    }
    const fields = { start: new Date(start).toISOString(), end: new Date(end).toISOString() };
    $('event-range').textContent = `${dayLabel(start)} · ${time(start)}–${time(end)} · ${recordFormat(end-start)}`;
    if (!selected) { editingDraft = fields; showDraft(fields); }
  }
  function beginDrag(pointer, event, list, node, edge) {
    if (pointer.button !== 0 || controller.snapshot().busy || getQuery().status !== 'ready' || event && readOnlyReason(event)) return;
    if (!event && !creationArea(list, pointer.clientX)) return;
    if (pointer.target.closest('.event-handle')) pointer.stopPropagation();
    dragging = { id:pointer.pointerId, event, list, node, edge, x:pointer.clientX, y:pointer.clientY, fields:event || newFields(list,pointer.clientY), moved:false, range:controller.snapshot().range.start };
    if (!event) showDraft(dragging.fields);
    if (pointer.isTrusted) node.setPointerCapture(pointer.pointerId);
  }
  function cancelDrag() {
    if (!dragging) return;
    const previous = dragging; dragging = null;
    previous.node.classList.remove('is-dragging'); clearDraft();
    if (previous.node.hasPointerCapture(previous.id)) previous.node.releasePointerCapture(previous.id);
  }
  function requestDelete() {
    const reason = mutationReason(selected, { deleting:true });
    if (reason) { announce(reason); $('event-feedback').textContent = reason; return; }
    pendingDelete = true; $('event-delete-confirm').hidden = false; $('event-delete-confirm').querySelector('button').focus(); }
  function bind() {
    const range = document.createElement('p'); range.id = 'event-range'; range.setAttribute('role','status'); $('event-reason').before(range);
    for (const id of ['event-start','event-end']) $(id).addEventListener('input', editorRange);
    $('event-scope').querySelector('[value="futureEvents"]')?.remove();
    new ResizeObserver(entries => controller.setWidth(entries[0].contentRect.width >= 720)).observe($('calendar-view'));
    $('schedule-prev').addEventListener('click', () => void controller.navigate(-1));
    $('schedule-next').addEventListener('click', () => void controller.navigate(1));
    $('schedule-today').addEventListener('click', () => { scrollRange = ''; void controller.navigate(0); });
    $('schedule-modes').addEventListener('click', event => { if (event.target.dataset.mode) void controller.setMode(event.target.dataset.mode); });
    $('schedule-refresh').addEventListener('click', () => void controller.refresh());
    $('schedule-new').addEventListener('click', () => { const start = new Date(controller.snapshot().range.start); start.setHours(9); openEditor(null, { start:start.toISOString(), end:new Date(+start+3600000).toISOString() }); });
    $('schedule-undo').addEventListener('click', () => void resultOf(controller.undoLast(), 'Edición deshecha.'));
    $('event-close').addEventListener('click', closeEditor);
    $('event-editor').addEventListener('toggle', event => { if (event.newState === 'closed') {
      if (!$('event-editor').matches(':popover-open') && !dragging) clearDraft();
      const target = [...$('schedule-days').querySelectorAll('button')].find(node => node.dataset.occurrenceKey === returnKey);
      (target || $('schedule-new')).focus({preventScroll:true});
    } });
    $('event-form').addEventListener('submit', event => {
      event.preventDefault(); if (!$('event-form').reportValidity()) return;
      void resultOf(controller.mutate(selected, { title:$('event-title').value, start:isoValue($('event-start').value), end:isoValue($('event-end').value) }, { scope:$('event-scope').value }));
    });
    $('event-delete').addEventListener('click', requestDelete);
    $('event-delete-cancel').addEventListener('click', () => { pendingDelete = false; $('event-delete-confirm').hidden = true; $('event-delete').focus(); });
    $('event-delete-yes').addEventListener('click', () => { if (pendingDelete) void resultOf(controller.mutate(selected, null, { deleting:true, scope:$('event-scope').value }), 'Bloque eliminado. Puedes deshacer con ⌘Z.'); });
    $('event-kind').addEventListener('change', () => { if (selected && !selected.segment) { overrideEvent(selected,$('event-kind').value); closeEditor(); announce('Clasificación de la serie guardada.'); } });
    $('event-start-block').addEventListener('click', async () => { if (selected) { closeEditor(); await startEvent(selected); } });
    for (const [id, keep] of [['conflict-calendar',true],['conflict-deepwork',false]]) $(id).addEventListener('click', () => {
      const promise = controller.snapshot().conflict ? controller.resolveConflict(keep) : resolveSyncConflict(getConflicts()[0], keep);
      void resultOf(promise, keep ? 'Se conserva lo del Calendario.' : 'Se aplica lo de Deep Work.');
    });
    document.addEventListener('keydown', event => {
      if (event.key === 'Escape' && dragging) { cancelDrag(); event.preventDefault(); }
      if ((event.metaKey || event.ctrlKey) && !event.shiftKey && event.key.toLowerCase() === 'z' && undoFromMenu()) event.preventDefault();
    });
    document.addEventListener('pointermove', pointer => {
      const drag = dragging; if (!drag || drag.id !== pointer.pointerId || Math.hypot(pointer.clientX-drag.x,pointer.clientY-drag.y)<5 && !drag.moved) return;
      drag.moved = true; if (drag.event) drag.node.classList.add('is-dragging');
      const delta = Math.round((pointer.clientY-drag.y)/64*60/5)*5;
      if (drag.edge === 'create') {
        const anchor = new Date(drag.fields.start);
        drag.next = selectedInterval(drag.list.parentElement.dataset.date, anchor.getHours()*60+anchor.getMinutes(), pointMinute(drag.list,pointer.clientY));
      }
      else {
        drag.next = movedFields(drag.event,delta,drag.edge === 'end');
        if (drag.edge === 'start') drag.next.end = drag.event.end;
        const targetDay = [...$('schedule-days').children].find(day => { const rect = day.getBoundingClientRect(); return pointer.clientX >= rect.left && pointer.clientX < rect.right; });
        if (targetDay) {
          const days = Math.round((Date.parse(targetDay.dataset.date) - Date.parse(drag.list.parentElement.dataset.date))/86400000);
          for (const field of drag.edge === 'move' ? ['start','end'] : [drag.edge]) {
            const date = new Date(drag.next[field]); date.setDate(date.getDate()+days); drag.next[field] = date.toISOString();
          }
        }
      }
      showDraft(drag.next, drag.event);
      pointer.preventDefault();
    });
    document.addEventListener('pointerup', pointer => {
      const drag = dragging; if (!drag || drag.id !== pointer.pointerId) return;
      const moved = drag.moved, next = drag.next;
      if (moved) { drag.node.dataset.dragged = 'true'; setTimeout(() => delete drag.node.dataset.dragged, 0); }
      cancelDrag();
      if (!moved) { if (!drag.event) openEditor(null, drag.fields); return; }
      if (!next) return;
      if (Date.parse(next.end) <= Date.parse(next.start)) { announce('El final debe ser posterior al inicio.'); return; }
      if (!drag.event) openEditor(null,next); else editOrAsk(drag.event,next);
    });
    document.addEventListener('pointercancel',cancelDrag); window.addEventListener('blur',cancelDrag);
    $('schedule-days').addEventListener('lostpointercapture',cancelDrag);
  }
  function undoFromMenu() {
    if ($('calendar-view').hidden || document.activeElement?.matches('input,textarea,select,[contenteditable=true]')) return false;
    void resultOf(controller.undoLast(), 'Edición deshecha.'); return true;
  }
  return { render, bind, openEditor, undoFromMenu };
}
