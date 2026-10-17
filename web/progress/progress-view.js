import { $ } from '../shared/dom.js';
import { hm, recordFormat } from '../shared/format.js';
import { recentObjectives as objectiveOptions } from './progress.js';

export function createProgressView({
  state,
  totals,
  goalText,
  renderCalendar,
  persist,
  render,
  syncCalendar,
  offerUndo
}) {
  const historyPageSize = 20;
  let historyLimit = historyPageSize;

  function renderProgress() {
    renderCalendar();
    const week = totals(),
      goal = state.settings.dailyGoalMin * 60000,
      max = Math.max($('history-options').open ? goal * 1.25 : 60000, ...week.amounts);
    $('week-total').textContent = hm(week.total);
    $('goal-value').textContent = goalText();
    $('chart').replaceChildren();
    $('chart-labels').replaceChildren();
    const line = document.createElement('div');
    line.className = 'goal-line';
    line.textContent = goalText();
    line.style.bottom = `${(goal / max) * 100}%`;
    if ($('history-options').open) $('chart').append(line);
    week.dates.forEach((date, index) => {
      const day = document.createElement('div');
      day.className = 'chart-day' + (index === 6 ? ' today' : '');
      const track = document.createElement('div');
      track.className = 'bar-track';
      const bar = document.createElement('div');
      bar.className = 'bar' + (week.amounts[index] ? '' : ' zero');
      bar.style.height = `${Math.max(1.5, (week.amounts[index] / max) * 100)}%`;
      const label = document.createElement('span');
      label.textContent = new Intl.DateTimeFormat('es', { weekday: 'narrow' }).format(date);
      day.title = `${date.toLocaleDateString('es', { weekday: 'long', day: 'numeric' })}: ${hm(week.amounts[index])}`;
      day.setAttribute('aria-label', day.title);
      track.append(bar);
      day.append(track);
      $('chart').append(day);
      if (index === 6) label.className = 'today';
      $('chart-labels').append(label);
    });
    $('history').replaceChildren();
    if (!state.sessions.length) {
      const p = document.createElement('p');
      p.className = 'empty';
      p.textContent = 'Aquí aparecerán tus sesiones.';
      $('history').append(p);
    }
    const visibleCount = Math.min(historyLimit, state.sessions.length);
    $('history-count').hidden = visibleCount >= state.sessions.length;
    $('history-count').textContent = $('history-count').hidden ? '' : `Últimas ${visibleCount} de ${state.sessions.length}`;
    $('history-more').hidden = visibleCount >= state.sessions.length;
    state.sessions.slice(0, historyLimit).forEach((session) => {
      const row = document.createElement('div');
      row.className = 'history-row';
      const info = document.createElement('div'),
        title = document.createElement('strong'),
        meta = document.createElement('small'),
        duration = document.createElement('span');
      title.textContent = session.objective || 'Deep work';
      meta.textContent = new Date(session.endedAt).toLocaleDateString('es', { day: 'numeric', month: 'short' });
      info.append(title, meta);
      const quality = ['', 'Dispersa', 'A ratos', 'Profunda'][session.quality];
      const note = session.result || session.reviewDraft;
      if (note || quality) {
        const details = document.createElement('details'), summary = document.createElement('summary');
        details.className = 'history-details';
        summary.textContent = 'Nota y detalles';
        details.append(summary);
        for (const text of [note, quality && `Valoración anterior: ${quality}`].filter(Boolean)) {
          const line = document.createElement('small'); line.textContent = text; details.append(line);
        }
        info.append(details);
      }
      duration.className = 'session-time';
      duration.textContent = recordFormat(session.elapsedMs);
      const actions = document.createElement('div');
      actions.className = 'history-actions';
      const remove = document.createElement('button');
      remove.type = 'button';
      remove.className = 'delete-session';
      remove.textContent = 'Eliminar';
      remove.setAttribute('aria-label', `Eliminar sesión: ${session.objective || 'Deep work'}`);
      remove.addEventListener('click', () => {
        deleteSession(session);
        $('undo').focus();
      });
      actions.append(duration);
      info.append(remove);
      row.append(info, actions);
      $('history').append(row);
    });
  }

  function deleteSession(session) {
    const index = state.sessions.indexOf(session);
    if (index < 0) return;
    if (session.calendarEvent || session.calendarPending) {
      state.calendarDeletions.push(structuredClone(session));
      session.calendarPending = true;
    }
    state.sessions.splice(index, 1);
    persist();
    render();
    syncCalendar();
    offerUndo('Sesión eliminada.', () => {
      if (session.calendarPending) session.calendarRestore = true;
      state.sessions.splice(Math.min(index, state.sessions.length), 0, session);
      $('session-tab').focus();
      syncCalendar();
    });
  }

  function recentObjectives() {
    const objectives = objectiveOptions(state.sessions);
    $('recent-objectives').replaceChildren(
      ...objectives.map((value) => Object.assign(document.createElement('option'), { value }))
    );
  }
  function bindGoals() {
    $('history-options').addEventListener('toggle', render);
    $('history-more').addEventListener('click', () => {
      const previousCount = Math.min(historyLimit, state.sessions.length);
      historyLimit += historyPageSize;
      renderProgress();
      $('history').children[previousCount]?.querySelector('button')?.focus();
    });
    $('goal-down').addEventListener('click', () => {
      state.settings.dailyGoalMin = Math.max(30, state.settings.dailyGoalMin - 30);
      persist();
      render();
    });
    $('goal-up').addEventListener('click', () => {
      state.settings.dailyGoalMin = Math.min(600, state.settings.dailyGoalMin + 30);
      persist();
      render();
    });
  }

  return { bindGoals, renderProgress, deleteSession, recentObjectives };
}
