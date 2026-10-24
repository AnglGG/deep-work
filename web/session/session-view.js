import { workKinds, workKind } from '../shared/work-kinds.js';
import { Commands } from '../shared/protocol.js';
import { $ } from '../shared/dom.js';
import { clockText, stopwatchText, hm } from '../shared/format.js';
import { createDialRenderer } from './dial-renderer.js';
import { createDurationDial } from './duration-dial-view.js';
import { validDuration, isStopwatch } from './session.js';
export function createSessionView({
  state,
  totals,
  goalText,
  getSnapshot,
  refresh,
  persist,
  setMinutes,
  setMode,
  setKind,
  notify,
  start,
  haptic,
  getPreparation = () => null,
  getPreparedKind = () => null,
  detachDuration = () => {}
}) {
  const todayDuration = ms => hm(ms) + (ms >= 3600000 && Math.floor(ms / 60000) % 60 ? ' min' : '');
  let lastProgress = 0,
    idleTimer,
    durationEditor = null,
    durationErrorTimer;
  const dialRenderer = createDialRenderer($('dial-object'));
  const dialState = { get active() { return state.active; }, get settings() { return getPreparation() && !state.active ? { ...state.settings, mode: 'timer', minutes: getPreparation() } : state.settings; } };
  const durationDial = createDurationDial({ state: dialState, isLocked: () => Boolean(getPreparation()), isEditing: () => Boolean(durationEditor),
    setMinutes, edit: editDuration, render: () => renderClock(), persist, haptic, presentation: dialRenderer });
  function renderClock(snapshot = getSnapshot()) {
    const activeSession = state.active,
      remaining = snapshot.remaining,
      stopwatch = isStopwatch(activeSession || dialState.settings);
    if (!durationEditor) {
      const text = stopwatch ? stopwatchText(snapshot.elapsed) : clockText(remaining);
      if ($('clock').textContent !== text) $('clock').textContent = text;
      $('clock').classList.toggle('long-clock', $('clock').textContent.length > 5);
      $('clock').setAttribute(
        'aria-label',
        stopwatch ? 'Tiempo transcurrido' : activeSession
          ? 'Tiempo restante'
          : `Duración: ${dialState.settings.minutes} minutos. Clic para escribir`
      );
    }
    const input = durationEditor?.input,
      draft = input && /^\d{0,4}$/.test(input.value) ? input.value : String(durationEditor?.previous ?? ''),
      editing = input ? { start: input.selectionStart ?? 0, end: input.selectionEnd ?? 0 } : false;
    // The native input owns editing; the same recessed segments paint its value and selection.
    $('clock').style.setProperty('opacity', input && dialRenderer.available ? '0' : '', 'important');
    dialRenderer.update({ text: input ? draft + ':00' : stopwatch ? stopwatchText(snapshot.elapsed) : clockText(remaining),
      paused: activeSession?.phase === 'paused', running: Boolean(activeSession), editing });
    const idleProgress = durationDial.sync();
    const progress = activeSession ? (stopwatch ? snapshot.elapsed % 3600000 / 3600000
      : snapshot.elapsed / activeSession.targetMs) : idleProgress;
    const hours = stopwatch ? Math.floor(snapshot.elapsed / 3600000) : 0;
    const dots = $('hour-dots');
    if (dots.childElementCount !== hours) {
      dots.replaceChildren(...Array.from({ length: hours }, (_, index) => {
        const dot = document.createElementNS('http://www.w3.org/2000/svg', 'circle');
        dot.setAttribute('cx', String(120 + (index - (hours - 1) / 2) * 8));
        dot.setAttribute('cy', '76');
        dot.setAttribute('r', '2.4');
        return dot;
      }));
    }
    if (activeSession && progress < lastProgress - 0.001) {
      $('dial').classList.add('instant');
      void $('dial').offsetWidth;
      requestAnimationFrame(() => $('dial').classList.remove('instant'));
    }
    lastProgress = progress;
    $('dial').style.setProperty('--p', String(progress));
    $('head').style.transform = `rotate(${progress * 360}deg)`;
    let label = !activeSession ? (stopwatch ? 'sin límite' : '')
      : activeSession.phase === 'paused' ? 'en pausa' : stopwatch ? 'transcurrido' : 'quedan';
    if (activeSession) label += ` · ${workKind(activeSession.kind).label.toLowerCase()}`;
    if ($('dial-label').textContent !== label) $('dial-label').textContent = label;
    $('dial-label').classList.toggle('editable', (!activeSession && !stopwatch) || Boolean(durationEditor));
    const week = totals(),
      goal = state.settings.dailyGoalMin * 60000,
      deepToday = todayDuration(week.byKind.deep.amounts[6]) + ' profundo',
      totalToday = `${todayDuration(week.amounts[6])} total`;
    if ($('today-text').textContent !== `Hoy ${deepToday}${totalToday}`) $('today-text').replaceChildren(
      'Hoy ',
      Object.assign(document.createElement('strong'), { textContent: deepToday }),
      Object.assign(document.createElement('span'), { className: 'today-total', textContent: totalToday })
    );
    $('today-bar').parentElement.hidden = $('progress-view').hidden || !$('history-options').open;
    $('today-bar').style.width = `${Math.min(100, (week.byKind.deep.amounts[6] / goal) * 100)}%`;
  }

  function render(snapshot = getSnapshot()) {
    const activeSession = state.active,
      active = Boolean(activeSession),
      restoreFocus = !active && Boolean(document.activeElement?.closest('#running-controls'));
    document.body.dataset.mode = (activeSession || dialState.settings).mode || 'timer';
    for (const button of document.querySelectorAll('button[data-mode]')) {
      button.setAttribute('aria-pressed', String(button.dataset.mode === document.body.dataset.mode));
      button.disabled = active;
    }
    const preparedKind = getPreparedKind();
    $('work-kind').title = preparedKind ? 'Clasificar la serie del bloque del calendario' : '';
    for (const button of $('work-kind').querySelectorAll('button')) {
      button.setAttribute('aria-pressed', String(button.dataset.kind === workKind(activeSession?.kind ?? preparedKind ?? state.settings.kind).id));
      button.disabled = active;
    }
    document.body.dataset.active = String(active);
    document.body.dataset.phase = activeSession?.phase || 'ready';
    if (activeSession?.phase !== 'running') wake();
    $('objective').value = active ? activeSession.objective : $('objective').value;
    $('objective').hidden = active && !activeSession.objective;
    $('objective').disabled = active;
    $('objective').title = activeSession?.objective || '';
    if (durationEditor) $('clock').setAttribute('role', 'group');
    else $('clock').removeAttribute('role');
    $('clock').tabIndex = -1;
    if (!active && !durationEditor) {
      $('clock').textContent = clockText(state.settings.minutes * 60000);
      $('clock').setAttribute(
        'aria-label',
        `Duración: ${dialState.settings.minutes} minutos. Clic para escribir`
      );
    }
    $('start').hidden = active;
    $('running-controls').hidden = !active;
    if (restoreFocus) $('start').focus({ preventScroll: true });
    $('pause').textContent = activeSession?.phase === 'running' ? 'Pausar' : 'Continuar';
    renderClock(snapshot);
  }

  function animateDial(name) {
    const dial = $('dial');
    dial.classList.remove('enter');
    void dial.offsetWidth;
    if (name !== 'enter') return;
    dial.classList.add(name);
    dial.addEventListener('animationend', () => dial.classList.remove(name), { once: true });
  }

  function finishDurationEdit(save = true) {
    if (!durationEditor) return true;
    const { input, previous } = durationEditor,
      restoreFocus = document.activeElement === input,
      value = input.value.trim(),
      minutes = Number(value),
      valid = validDuration(value);
    durationEditor = null;
    if (save && valid) setMinutes(minutes);
    else if (save && !valid) setMinutes(previous);
    const clock = $('clock');
    clock.classList.remove('clock-editor');
    clock.style.removeProperty('opacity');
    clock.replaceChildren(clockText(state.settings.minutes * 60000));
    clock.removeAttribute('role');
    clock.tabIndex = -1;
    refresh();
    if (restoreFocus) $('dial').focus({ preventScroll: true });
    if (save && valid) {
      persist();
      notify('');
    } else if (save && !valid) {
      const message = 'Escribe entre 1 y 1440 minutos';
      notify(message);
      clearTimeout(durationErrorTimer);
      durationErrorTimer = setTimeout(() => {
        if ($('storage-status').textContent === message) notify('');
      }, 3500);
    }
    return !save || valid;
  }

  function editDuration() {
    if (state.active || isStopwatch(state.settings) || durationEditor) return;
    detachDuration();
    const clock = $('clock'),
      editor = document.createElement('span'),
      input = document.createElement('input'),
      suffix = document.createElement('span');
    durationEditor = { previous: state.settings.minutes, input };
    editor.className = 'clock-editor';
    input.type = 'text';
    input.inputMode = 'numeric';
    input.setAttribute('aria-label', 'Duración en minutos');
    input.value = String(state.settings.minutes);
    suffix.className = 'clock-suffix';
    suffix.textContent = ':00';
    editor.append(input, suffix);
    clock.replaceChildren(editor);
    clock.classList.add('clock-editor');
    clock.setAttribute('role', 'group');
    clock.tabIndex = -1;
    input.addEventListener('keydown', (event) => {
      event.stopPropagation();
      if (event.key === 'Enter') {
        event.preventDefault();
        finishDurationEdit(true);
      } else if (event.key === 'Escape') {
        event.preventDefault();
        finishDurationEdit(false);
      } else if (event.key === 'ArrowUp' || event.key === 'ArrowDown') {
        event.preventDefault();
        const step = event.shiftKey ? 5 : 1,
          base = /^\d+$/.test(input.value) ? Number(input.value) : durationEditor.previous;
        input.value = String(
          Math.max(1, Math.min(1440, base + (event.key === 'ArrowUp' ? step : -step)))
        );
        input.select();
        renderClock();
      }
    });
    for (const type of ['input', 'select', 'keyup', 'click']) input.addEventListener(type, () => renderClock());
    input.addEventListener('blur', () => finishDurationEdit(true));
    renderClock();
    input.focus();
    input.select();
    renderClock();
  }

  function sleepSoon() {
    clearTimeout(idleTimer);
    idleTimer = setTimeout(() => {
      if (state.active?.phase === 'running' && !$('sound-menu').open && $('progress-view').hidden
          && !document.querySelector('nav:focus-within, .controls:focus-within, footer:focus-within')
          && !document.activeElement?.closest('nav, .controls, footer'))
        document.body.dataset.idle = 'true';
    }, 2500);
  }

  function wake() {
    document.body.dataset.idle = 'false';
    sleepSoon();
  }
  function bindDuration() {
    $('work-kind').replaceChildren(...workKinds.map(kind => {
      const button = document.createElement('button');
      button.type = 'button'; button.dataset.kind = kind.id; button.textContent = kind.label;
      button.addEventListener('click', () => { if (setKind(kind.id)) { persist(); refresh(); } });
      return button;
    }));
    $('duration-edit').addEventListener('click', editDuration);
    for (const button of document.querySelectorAll('[data-minutes]')) button.addEventListener('click', () => {
      if (state.active) return;
      detachDuration();
      setMinutes(Number(button.dataset.minutes)); persist(); refresh();
    });
    durationDial.bind();
    for (const button of document.querySelectorAll('button[data-mode]')) {
      button.addEventListener('click', () => {
        if (state.active) return;
        if (durationEditor) finishDurationEdit(true);
        setMode(button.dataset.mode);
        persist(); refresh();
      });
    }
    document.addEventListener(
      'keydown',
      (event) => {
        if (durationEditor && (event.metaKey || event.ctrlKey) && event.key === 'Enter') {
          event.preventDefault();
          event.stopImmediatePropagation();
          if (finishDurationEdit(true)) start();
        }
      },
      true
    );

  }

  function bindActions({ start, command, finish }) {
    ['mousemove', 'pointerdown', 'keydown', 'focusin'].forEach((type) =>
      document.addEventListener(type, wake, { passive: true })
    );

    document.addEventListener('focusout', sleepSoon);

    $('session-form').addEventListener('submit', (event) => {
      event.preventDefault();
      start();
    });
    $('pause').addEventListener('click', () => command(Commands.toggle));
    $('finish').addEventListener('click', finish);
  }

  return {
    bindActions,
    bindDuration,
    renderClock,
    render,
    animateDial,
    finishDurationEdit,
    editDuration,
    sleepSoon,
    wake,
    isEditing: () => Boolean(durationEditor)
  };
}
