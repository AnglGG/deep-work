import { $ } from '../shared/dom.js';

export function createPreparationView({ preparation, state, getUpcoming, setDuration, refresh }) {
  let renderedPreparation = '';
  function renderUpcoming() {
    const current = preparation.context(), focus = current.focus;
    const signature = JSON.stringify([current.focusKey, focus?.title, Boolean(state.active)]);
    const changed = signature !== renderedPreparation;
    renderedPreparation = signature;
    document.body.dataset.focus = String(Boolean(focus));
    $('upcoming').hidden = !focus;
    $('upcoming').style.visibility = state.active ? 'hidden' : '';
    $('upcoming').inert = Boolean(state.active);
    $('objective').value = preparation.objective($('objective').value);
    const time = focus ? new Intl.DateTimeFormat('es', { hour: '2-digit', minute: '2-digit' }).format(new Date(focus.end)) : '';
    $('upcoming-title').textContent = focus ? `🎯 ${$('objective').value === focus.title ? 'Bloque del calendario' : focus.title.replace(/🎯\s*/g, '').trim()}` : '';
    $('upcoming').title = focus ? `${focus.title}. El primer tramo actualiza el evento propio sin invitados o crea uno separado; Deshacer el cierre conserva los tramos.${preparation.durationMinutes() === null ? ' Duración personalizada; conserva el vínculo con el evento.' : ''}` : '';
    $('upcoming-title').title = $('upcoming-title').textContent;
    $('upcoming-time').textContent = focus ? `· hasta ${time}` : '';
    $('start').firstChild.textContent = current.button + ' ';
    $('start').title = focus ? 'Empezar bloque (⌘↵). El primer tramo actualiza el evento propio sin invitados o crea uno separado; Deshacer el cierre conserva los tramos.' : 'Empezar (⌘↵)';
    $('meeting-warning').hidden = !current.meeting;
    $('meeting-warning').style.visibility = state.active ? 'hidden' : '';
    $('meeting-warning').inert = Boolean(state.active);
    $('meeting-title').textContent = current.meeting ? `${current.meeting.title} ${current.startsIn ? `en ${current.startsIn} min` : 'en curso'}` : '';
    $('meeting-title').title = $('meeting-title').textContent;
    $('meeting-adjust').hidden = !current.adjustMinutes;
    $('meeting-adjust').textContent = current.adjustMinutes ? `· Ajustar a ${current.adjustMinutes}` : '';
    $('duration-presets').hidden = state.settings.mode === 'stopwatch';
    $('duration-presets').style.visibility = state.active ? 'hidden' : '';
    $('duration-presets').inert = Boolean(state.active);
    document.querySelector('.duration-context').hidden = $('duration-presets').hidden && $('meeting-warning').hidden;
    $('upcoming-refresh').disabled = getUpcoming().status === 'loading';
    return changed;
  }
  function bind() {
    $('focus-dismiss').addEventListener('click', () => {
      const focus = preparation.context().focus;
      if (focus) preparation.dismiss();
      renderUpcoming(); refresh(); $('start').focus({ preventScroll: true });
    });
    $('meeting-adjust').addEventListener('click', () => {
      const minutes = preparation.context().adjustMinutes;
      if (!minutes) return;
      preparation.detachDuration(); setDuration(minutes); refresh();
    });
    $('objective').addEventListener('input', renderUpcoming);
  }
  return { render: renderUpcoming, bind };
}
