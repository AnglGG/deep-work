import { $ } from '../shared/dom.js';
import { hm } from '../shared/format.js';
import { planKey, outcomeLabels } from './planning.js';

export function createPlanningView({ getEntries, update, isBusy, openEvent, notify }) {
  let selectedKey = null, editorKey = null, editorEvent = null, signature = '';
  function selection(entries = getEntries()) {
    if (selectedKey !== null) return entries.find(entry => entry.key === selectedKey);
    return [...entries].reverse().find(entry => entry.records.some(record => record.phase === 'finished') && !entry.outcome)
      || entries.find(entry => entry.priority && !entry.outcome && Date.parse(entry.event.end) <= Date.now());
  }
  function render() {
    if ($('calendar-view').hidden) return;
    const entries = getEntries(), priorities = entries.filter(entry => entry.priority);
    const next = JSON.stringify([selectedKey, editorKey, isBusy(), entries.map(entry => [entry.key, entry.event.title,
      entry.event.start, entry.event.end, Date.parse(entry.event.end) <= Date.now(), entry.priority, entry.expectation,
      entry.outcome, entry.elapsedMs, entry.records.some(record => record.phase === 'finished')])]);
    if (next === signature) return;
    signature = next;
    const done = priorities.filter(entry => entry.outcome === 'complete').length;
    $('planning-count').textContent = priorities.length ? `${done} de ${priorities.length} prioridades completadas` : 'Elige tus prioridades';
    $('planning-choose').disabled = !entries.length;
    $('plan-priority').disabled = isBusy();
    $('plan-expectation').disabled = isBusy();
    $('plan-review').disabled = isBusy();
    $('planning-clear').disabled = isBusy();
    const planned = entries.reduce((sum, entry) => sum + Date.parse(entry.event.end) - Date.parse(entry.event.start), 0);
    $('planning-time').textContent = `${hm(planned)} previstos`;
    const steps = JSON.stringify(priorities.map(entry => [entry.key, entry.outcome]));
    if ($('planning-steps').dataset.signature !== steps) {
      $('planning-steps').dataset.signature = steps;
      $('planning-steps').replaceChildren(...priorities.map(entry => {
        const step = document.createElement('span'); step.classList.toggle('complete', entry.outcome === 'complete'); return step;
      }));
    }
    const entry = selection(entries);
    $('planning-review').hidden = !entry;
    if (entry) {
      $('planning-heading').textContent = entry.expectation ? `¿Has terminado «${entry.expectation}»?` : `¿Has completado «${entry.event.title}»?`;
      $('planning-recorded').textContent = entry.records.length ? `${hm(entry.elapsedMs)} registrados` : 'Sin tiempo registrado';
      for (const button of $('planning-outcomes').querySelectorAll('button')) {
        button.setAttribute('aria-pressed', String(entry.outcome === button.dataset.outcome));
        button.disabled = isBusy();
      }
      $('planning-clear').hidden = !entry.outcome;
      $('planning-feedback').classList.toggle('achieved', entry.outcome === 'complete');
      $('planning-feedback').textContent = entry.outcome === 'complete'
        ? priorities.length && done === priorities.length ? 'Tus prioridades, completadas.' : 'Bloque completado.'
        : entry.outcome === 'partial' ? 'Avance conservado. Puedes continuar después.'
        : entry.outcome === 'missed' ? 'No hecho. El tiempo dedicado se conserva.'
        : entry.records.length ? 'Tiempo guardado. Resultado pendiente de revisar.' : 'Sin tiempo registrado. Puedes marcar el resultado.';
    }
    if (editorEvent) {
      const entry = entries.find(value => value.key === editorKey);
      $('plan-priority').checked = entry?.priority === true;
      if (document.activeElement !== $('plan-expectation')) $('plan-expectation').value = entry?.expectation || '';
      $('plan-local-status').textContent = isBusy() ? 'Guardando…' : entry?.outcome ? `Resultado: ${outcomeLabels[entry.outcome]}. Solo en Deep Work.` : 'Solo en Deep Work. No cambia el evento de Calendar.';
    }
  }
  function select(event) {
    signature = '';
    const entry = event.segment ? getEntries().find(value => value.records.some(record => record.id === event.sessionID))
      : getEntries().find(value => value.key === planKey(event));
    selectedKey = entry?.key || '';
    editorEvent = !event.segment && entry ? event : null; editorKey = entry?.key || null;
    $('plan-fields').hidden = !editorEvent;
    render();
  }
  async function save(fields, event = selection()?.event) {
    if (!event) return;
    const result = await update(event, fields);
    if (result.error) { notify(result.error); $('planning-feedback').textContent = result.error; return; }
    render();
    if (fields.outcome === 'complete' && result.changed) celebrate();
  }
  function celebrate() {
    if (document.documentElement.classList.contains('verify') || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const panel = $('planning-feedback');
    panel.animate?.([{ opacity: .5 }, { opacity: 1 }], { duration: 250, easing: 'ease-out' });
    const burst = $('planning-burst'); burst.replaceChildren();
    for (let index = 0; index < 10; index++) {
      const piece = document.createElement('i'); burst.append(piece);
      const angle = index / 10 * Math.PI * 2;
      const animation = piece.animate?.([{ transform: 'translate(0,0)', opacity: 1 },
        { transform: `translate(${Math.cos(angle)*75}px,${Math.sin(angle)*50-25}px) rotate(${index*35}deg)`, opacity: 0 }],
      { duration: 550, easing: 'cubic-bezier(.16,.8,.3,1)', fill: 'forwards' });
      if (animation) animation.onfinish = () => piece.remove(); else piece.remove();
    }
  }
  function bind() {
    $('planning-outcomes').addEventListener('click', event => {
      const button = event.target.closest('button[data-outcome]'); if (button) void save({ outcome: button.dataset.outcome });
    });
    $('planning-clear').addEventListener('click', () => void save({ outcome: null }));
    $('planning-choose').addEventListener('click', () => {
      const entries = getEntries(), entry = entries.find(value => !value.priority) || entries[0];
      if (entry) openEvent(entry.event);
    });
    $('plan-priority').addEventListener('change', () => void save({ priority: $('plan-priority').checked }, editorEvent));
    $('plan-expectation').addEventListener('change', () => void save({ expectation: $('plan-expectation').value }, editorEvent));
    $('plan-fields').addEventListener('keydown', event => {
      if (event.key === 'Enter' && event.target.tagName === 'INPUT') {
        event.preventDefault(); event.stopPropagation();
        // Commit a native text change on blur, without submitting Calendar's event form.
        $('event-close').focus();
      }
    });
    $('plan-review').addEventListener('click', () => { $('event-editor').hidePopover(); $('planning-outcomes').querySelector('button').focus({preventScroll:true}); });
  }
  function review(event) { selectedKey = planKey(event); editorEvent = null; render(); }
  return { render, select, review, bind };
}
