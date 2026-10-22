import { workKinds, workKind, emptyKindAmounts } from '../shared/work-kinds.js';
import { kindSelect } from '../shared/work-kind-view.js';
import { objectiveTotals, objectiveDuration } from './objective-totals.js';
import { $ } from '../shared/dom.js';
import { recordFormat } from '../shared/format.js';
import { recentObjectives as objectiveOptions } from './progress.js';

export function createProgressView({
  state,
  totals,
  goalText,
  render,
  actions
}) {
  const historyPageSize = 20;
  let historyLimit = historyPageSize;

  const breakdown = amounts => workKinds.map(kind => `${kind.label} ${objectiveDuration(amounts[kind.id])}`).join(' · ');

  function objectiveRow({ name, elapsedMs, percent, byKind }) {
    const row = document.createElement('div');
    row.className = 'objective-row';
    const label = document.createElement('span');
    label.className = 'objective-name';
    label.textContent = name; label.title = name;
    const time = document.createElement('span');
    time.className = 'objective-time'; time.textContent = objectiveDuration(elapsedMs);
    const share = document.createElement('span');
    share.className = 'objective-share';
    share.textContent = `${new Intl.NumberFormat('es', { maximumFractionDigits: 1 }).format(percent)} %`;
    const track = document.createElement('div'), bar = document.createElement('span');
    track.className = 'objective-track'; track.setAttribute('aria-hidden', 'true');
    bar.style.width = `${percent}%`; track.append(bar);
    row.append(label, time, share, track);
    const kinds = document.createElement('small');
    kinds.className = 'objective-kinds'; kinds.textContent = breakdown(byKind);
    row.append(kinds);
    return row;
  }

  function renderObjectives() {
    const period = state.settings.objectivePeriod;
    const { total, rows } = objectiveTotals(state.sessions, period, Date.now());
    for (const button of $('objective-period').querySelectorAll('button')) {
      button.setAttribute('aria-pressed', String(button.dataset.period === period));
    }
    $('objective-total').textContent = total ? `${objectiveDuration(total)} de trabajo · ${rows.length} ${rows.length === 1 ? 'objetivo' : 'objetivos'}` : 'Aún no hay sesiones guardadas en este periodo.';
    $('objective-rows').replaceChildren(...rows.slice(0, 6).map(objectiveRow));
    const others = rows.slice(6);
    $('objective-others').hidden = !others.length;
    $('objective-other-rows').replaceChildren(...others.map(objectiveRow));
    $('objective-others-summary').replaceChildren();
    if (others.length) {
      const elapsedMs = others.reduce((sum, row) => sum + row.elapsedMs, 0);
      const byKind = emptyKindAmounts();
      for (const row of others) for (const kind of workKinds) byKind[kind.id] += row.byKind[kind.id];
      $('objective-others-summary').append(objectiveRow({ byKind, name: `Otros (${others.length})`, elapsedMs, percent: elapsedMs / total * 100 }));
    }
  }

  let chartWeek, hoveredDay = null, focusedDay = null;
  const chartDays = [];
  function renderChartReadout() {
    const index = hoveredDay ?? focusedDay;
    const date = index === null ? null : chartWeek.dates[index];
    const label = date ? date.toLocaleDateString('es', { weekday: 'long', day: 'numeric' }) : 'Últimos 7 días';
    const amount = objectiveDuration(index === null ? chartWeek.total : chartWeek.amounts[index]);
    $('week-breakdown').textContent = breakdown(Object.fromEntries(workKinds.map(kind => [kind.id, index === null ? chartWeek.byKind[kind.id].total : chartWeek.byKind[kind.id].amounts[index]])));
    const caption = label.charAt(0).toUpperCase() + label.slice(1);
    if ($('week-label').textContent !== caption) $('week-label').textContent = caption;
    if ($('week-total').textContent !== amount) {
      $('week-total').textContent = amount;
      if (!matchMedia('(prefers-reduced-motion: reduce)').matches) {
        $('week-total').getAnimations().forEach(animation => animation.cancel());
        $('week-total').animate([{ opacity: .7 }, { opacity: 1 }], { duration: 160, easing: 'ease-out' });
      }
    }
  }

  function renderProgress() {
    renderObjectives();
    chartWeek = totals();
    const week = chartWeek,
      goal = state.settings.dailyGoalMin * 60000,
      max = Math.max($('history-options').open ? goal * 1.25 : 60000, ...week.amounts);
    renderChartReadout();
    $('goal-value').textContent = goalText();
    if (!chartDays.length) {
      const line = document.createElement('div');
      line.className = 'goal-line';
      $('chart').append(line);
      week.dates.forEach((_, index) => {
        const day = document.createElement('button');
        day.type = 'button'; day.className = 'chart-day' + (index === 6 ? ' today' : '');
        const track = document.createElement('div'), bar = document.createElement('div');
        track.className = 'bar-track'; bar.className = 'bar';
        track.setAttribute('aria-hidden', 'true');
        for (const kind of [...workKinds].reverse()) {
          const segment = document.createElement('span'); segment.dataset.kind = kind.id;
          segment.style.background = `var(${kind.color})`; bar.append(segment);
        }
        track.append(bar); day.append(track);
        day.addEventListener('pointerenter', () => { hoveredDay = index; renderChartReadout(); });
        day.addEventListener('pointerleave', () => { hoveredDay = null; renderChartReadout(); });
        day.addEventListener('focus', () => { hoveredDay = null; focusedDay = index; renderChartReadout(); });
        day.addEventListener('blur', () => { focusedDay = null; renderChartReadout(); });
        day.addEventListener('keydown', event => {
          const next = event.key === 'ArrowRight' ? (index + 1) % 7 : event.key === 'ArrowLeft' ? (index + 6) % 7 : event.key === 'Home' ? 0 : event.key === 'End' ? 6 : null;
          if (next !== null) { event.preventDefault(); chartDays[next].focus(); }
          if (event.key === 'Escape') { day.blur(); hoveredDay = null; renderChartReadout(); }
        });
        chartDays.push(day); $('chart').append(day);
        $('chart-labels').append(document.createElement('span'));
      });
    }
    const line = $('chart').querySelector('.goal-line');
    line.hidden = !$('history-options').open;
    line.textContent = goalText(); line.style.bottom = `${(goal / max) * 100}%`;
    week.dates.forEach((date, index) => {
      const day = chartDays[index], bar = day.querySelector('.bar');
      bar.className = 'bar' + (week.amounts[index] ? '' : ' zero');
      bar.style.height = `${Math.max(1.5, (week.amounts[index] / max) * 100)}%`;
      for (const kind of workKinds) bar.querySelector(`[data-kind=${kind.id}]`).style.height = `${week.amounts[index] ? week.byKind[kind.id].amounts[index] / week.amounts[index] * 100 : 0}%`;
      const label = $('chart-labels').children[index];
      label.textContent = new Intl.DateTimeFormat('es', { weekday: 'narrow' }).format(date);
      label.className = index === 6 ? 'today' : '';
      day.setAttribute('aria-label', `${date.toLocaleDateString('es', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' })}: ${objectiveDuration(week.amounts[index])}; ${breakdown(Object.fromEntries(workKinds.map(kind => [kind.id, week.byKind[kind.id].amounts[index]])))}`);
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
      title.textContent = session.objective || workKind(session.kind).label;
      meta.textContent = new Date(session.endedAt).toLocaleDateString('es', { day: 'numeric', month: 'short' });
      info.append(title, meta);
      const kind = kindSelect(session.kind, `Tipo de trabajo: ${session.objective || 'Sin objetivo'}`, async (value, restoreFocus) => {
        const saved = await actions.changeKind(session.id, value);
        if (restoreFocus) [...$('history').querySelectorAll('.kind-correction')].find(select => select.dataset.sessionId === session.id)?.focus({ preventScroll: true });
        return saved;
      });
      kind.dataset.sessionId = session.id;
      kind.disabled = actions.isSaving();
      info.append(kind);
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
      const controls = document.createElement('div');
      controls.className = 'history-actions';
      const remove = document.createElement('button');
      remove.type = 'button';
      remove.className = 'delete-session';
      remove.disabled = actions.isSaving();
      remove.textContent = 'Eliminar';
      remove.setAttribute('aria-label', `Eliminar sesión: ${session.objective || workKind(session.kind).label}`);
      remove.addEventListener('click', () => {
        void actions.deleteSession(session.id).then(removed => { if (removed) $('undo')?.focus(); });
      });
      controls.append(duration);
      info.append(remove);
      row.append(info, controls);
      $('history').append(row);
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
    for (const button of $('objective-period').querySelectorAll('button')) {
      button.addEventListener('click', () => actions.changeObjectivePeriod(button.dataset.period));
    }
    $('history-more').addEventListener('click', () => {
      const previousCount = Math.min(historyLimit, state.sessions.length);
      historyLimit += historyPageSize;
      renderProgress();
      $('history').children[previousCount]?.querySelector('button')?.focus();
    });
    $('goal-down').addEventListener('click', () => actions.changeGoal(-30));
    $('goal-up').addEventListener('click', () => actions.changeGoal(30));
  }

  return { bindGoals, renderProgress, recentObjectives };
}
