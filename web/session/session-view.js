import { Commands } from '../shared/protocol.js';
import { $ } from '../shared/dom.js';
import { clockText, hm } from '../shared/format.js';
import { validDuration } from './session.js';
export function createSessionView({
  state,
  totals,
  goalText,
  getSnapshot,
  refresh,
  suggestion,
  recentObjectives,
  renderMusic,
  renderYouTube,
  renderSoundControl,
  renderProgress,
  renderSoundSettings,
  persist,
  notify,
  start
}) {
  let lastProgress = 0,
    idleTimer,
    durationEditor = null,
    durationErrorTimer,
    clockHovered = false,
    clockFocused = false;
  function renderClock(snapshot = getSnapshot()) {
    const activeSession = state.active,
      remaining = snapshot.remaining;
    if (!durationEditor) {
      $('clock').textContent = clockText(remaining);
      $('clock').setAttribute(
        'aria-label',
        activeSession
          ? 'Tiempo restante'
          : `Duración: ${state.settings.minutes} minutos. Pulsa para cambiar`
      );
    }
    const progress = activeSession ? snapshot.elapsed / activeSession.targetMs : 0;
    if (progress < lastProgress - 0.001) {
      $('dial').classList.add('instant');
      void $('dial').offsetWidth;
      requestAnimationFrame(() => $('dial').classList.remove('instant'));
    }
    lastProgress = progress;
    $('dial').style.setProperty('--p', String(progress));
    $('head').style.transform = `rotate(${progress * 360}deg)`;
    const showEditHint = !activeSession && (durationEditor || clockHovered || clockFocused);
    $('dial-label').textContent = showEditHint
      ? 'editar'
      : !activeSession
        ? ''
        : activeSession.phase === 'paused'
          ? 'en pausa'
          : activeSession.phase === 'review'
            ? 'hecho'
            : 'quedan';
    $('dial-label').classList.toggle('editable', !activeSession || Boolean(durationEditor));
    const week = totals(),
      goal = state.settings.dailyGoalMin * 60000;
    $('today-text').replaceChildren(
      'Hoy ',
      Object.assign(document.createElement('strong'), { textContent: hm(week.amounts[6]) }),
      ` de ${goalText()}`
    );
    $('today-bar').style.width = `${Math.min(100, (week.amounts[6] / goal) * 100)}%`;
  }

  function render(snapshot = getSnapshot()) {
    const activeSession = state.active,
      active = Boolean(activeSession);
    document.body.dataset.active = String(active);
    document.body.dataset.phase = activeSession?.phase || 'ready';
    if (activeSession?.phase !== 'running') wake();
    $('objective').value = active ? activeSession.objective : $('objective').value;
    $('objective').hidden = active && !activeSession.objective;
    $('objective').disabled = active;
    document.querySelector('.duration').hidden = active;
    $('clock').setAttribute('role', active ? 'timer' : 'button');
    $('clock').tabIndex = active ? -1 : 0;
    if (!active && !durationEditor) {
      $('clock').textContent = clockText(state.settings.minutes * 60000);
      $('clock').setAttribute(
        'aria-label',
        `Duración: ${state.settings.minutes} minutos. Pulsa para cambiar`
      );
    }
    $('start').hidden = active;
    $('running-controls').hidden = !active;
    $('pause').textContent = activeSession?.phase === 'running' ? 'Pausar' : 'Continuar';
    $('distraction').disabled = activeSession?.phase !== 'running';
    $('distraction-count').textContent = activeSession?.interruptions
      ? String(activeSession.interruptions)
      : '';
    const hint = active ? null : suggestion();
    document.querySelectorAll('[data-minutes]').forEach((button) => {
      const minutes = Number(button.dataset.minutes);
      button.setAttribute('aria-pressed', String(minutes === state.settings.minutes));
      button.dataset.suggested = String(Boolean(hint?.reason) && hint.minutes === minutes);
    });
    $('suggestion').hidden = !hint?.reason;
    $('suggestion').textContent = hint?.reason || '';
    renderSoundSettings();
    recentObjectives();
    renderMusic();
    renderYouTube();
    renderSoundControl();
    renderClock(snapshot);
    if (!$('progress-view').hidden) renderProgress();
  }

  function animateDial(name) {
    const dial = $('dial');
    dial.classList.remove('enter', 'done');
    void dial.offsetWidth;
    dial.classList.add(name);
    dial.addEventListener('animationend', () => dial.classList.remove(name), { once: true });
  }

  function finishDurationEdit(save = true) {
    if (!durationEditor) return true;
    const { input, previous } = durationEditor,
      value = input.value.trim(),
      minutes = Number(value),
      valid = validDuration(value);
    durationEditor = null;
    if (save && valid) state.settings.minutes = minutes;
    else if (save && !valid) state.settings.minutes = previous;
    const clock = $('clock');
    clock.classList.remove('clock-editor');
    clock.replaceChildren(clockText(state.settings.minutes * 60000));
    clock.setAttribute('role', 'button');
    clock.tabIndex = 0;
    refresh();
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
    if (state.active || durationEditor) return;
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
      }
    });
    input.addEventListener('blur', () => finishDurationEdit(true));
    input.focus();
    input.select();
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
    $('clock').addEventListener('click', editDuration);
    $('clock').addEventListener('keydown', (event) => {
      if (!state.active && (event.key === 'Enter' || event.key === ' ')) {
        event.preventDefault();
        editDuration();
      }
    });
    $('clock').addEventListener('pointerenter', () => {
      clockHovered = true;
      if (!state.active && !durationEditor) $('dial-label').textContent = 'editar';
    });
    $('clock').addEventListener('pointerleave', () => {
      clockHovered = false;
      if (!clockFocused && !state.active && !durationEditor) $('dial-label').textContent = '';
    });
    $('clock').addEventListener('focus', () => {
      clockFocused = true;
      if (!state.active && !durationEditor) $('dial-label').textContent = 'editar';
    });
    $('clock').addEventListener('blur', () => {
      clockFocused = false;
      if (!clockHovered && !state.active && !durationEditor) $('dial-label').textContent = '';
    });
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
    document.querySelectorAll('[data-minutes]').forEach((button) =>
      button.addEventListener('click', () => {
        if (state.active) return;
        state.settings.minutes = Number(button.dataset.minutes);
        persist();
        refresh();
      })
    );
  }

  function bindActions({ start, command, distraction, finish }) {
    ['mousemove', 'pointerdown', 'keydown', 'focusin'].forEach((type) =>
      document.addEventListener(type, wake, { passive: true })
    );

    document.addEventListener('focusout', sleepSoon);

    $('session-form').addEventListener('submit', (event) => {
      event.preventDefault();
      start();
    });
    $('pause').addEventListener('click', () => command(Commands.toggle));
    $('distraction').addEventListener('click', distraction);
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
