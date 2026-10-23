import { $ } from '../shared/dom.js';

export function createOverlapView({ getContext, state, moveOccurrence, refresh }) {
  let proposal = null, undo = null, timer = null, busy = false;
  const format = value => new Date(value).toLocaleTimeString('es', {hour:'2-digit',minute:'2-digit'});
  function render() {
    const event = getContext().meeting;
    $('meeting-move').hidden = !event?.ownedWithoutGuests || Boolean(state.active);
    $('meeting-move').disabled = busy;
    if (proposal && (!event || event.eventID !== proposal.eventID)) cancel();
  }
  function cancel() {
    proposal = null; $('move-confirmation').hidden = true;
  }
  function bind() {
    $('meeting-move').addEventListener('click', () => {
      const context = getContext(), event = context.meeting;
      if (!event?.ownedWithoutGuests || state.active) return;
      proposal = { ...event };
      const start = context.sessionEnd;
      proposal.newStart = new Date(start).toISOString();
      proposal.newEnd = new Date(start + Date.parse(event.end) - Date.parse(event.start)).toISOString();
      $('move-description').textContent = `Mover «${event.title}» a ${format(proposal.newStart)}–${format(proposal.newEnd)}. Solo esta ocurrencia.`;
      $('move-confirmation').hidden = false; $('move-confirm').focus();
    });
    $('move-cancel').addEventListener('click', () => { cancel(); $('meeting-move').focus(); });
    $('move-confirmation').addEventListener('keydown', event => { if (event.key === 'Escape') { event.preventDefault(); cancel(); $('meeting-move').focus(); } });
    $('move-confirm').addEventListener('click', async () => {
      if (!proposal || busy) return;
      const expected = proposal; busy = true; $('move-confirm').disabled = true;
      const result = await moveOccurrence(expected, expected.newStart, expected.newEnd);
      busy = false; $('move-confirm').disabled = false; cancel();
      if (result.error) { $('move-status').textContent = result.error; $('agenda-summary').focus(); return; }
      undo = { original: expected, moved: result.event }; clearTimeout(timer);
      $('move-status').textContent = `Evento movido a ${format(result.event.start)}. Solo esta ocurrencia.`;
      $('move-undo').hidden = false; $('move-undo').focus();
      timer = setTimeout(() => { undo = null; if (document.activeElement === $('move-undo')) $('agenda-summary').focus(); $('move-undo').hidden = true; }, 8000);
      refresh();
    });
    $('move-undo').addEventListener('click', async () => {
      if (!undo || busy) return;
      const value = undo; busy = true; $('move-undo').disabled = true;
      const result = await moveOccurrence(value.moved, value.original.start, value.original.end);
      busy = false; $('move-undo').disabled = false; undo = null; clearTimeout(timer); $('move-undo').hidden = true;
      $('move-status').textContent = result.error || 'Movimiento deshecho.'; $('agenda-summary').focus(); refresh();
    });
  }
  return { render, bind };
}
