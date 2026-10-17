import { $ } from '../shared/dom.js';
import { beginDialDrag, moveDialDrag, dialMinutes, pointerAngle, wheelStep,
  keyboardMinutes, durationHaptic, DIAL_MIN, DIAL_MAX } from './duration-dial.js';

export function createDurationDial({ state, isEditing, edit, render, persist, haptic }) {
  const dial = $('dial');
  let drag = null, wheelRemainder = 0, lastWheel = 0, saveTimer, contextTimer;
  function available() { return !state.active && state.settings.mode !== 'stopwatch' && !isEditing(); }
  function context(show) {
    clearTimeout(contextTimer);
    dial.classList.toggle('adjusting', show);
    if (show) {
      const time = new Date(Date.now() + state.settings.minutes * 60000)
        .toLocaleTimeString('es-ES', { hour: '2-digit', minute: '2-digit' });
      $('dial-label').dataset.end = `Terminas a las ${time}`;
    }
  }
  function change(minutes, fine = false) {
    const kind = durationHaptic(state.settings.minutes, minutes, fine);
    if (minutes === state.settings.minutes) return false;
    state.settings.minutes = minutes;
    if (kind) haptic(kind);
    return true;
  }
  function delayedSave() {
    clearTimeout(saveTimer);
    saveTimer = setTimeout(() => { saveTimer = null; persist(); context(false); }, 350);
  }
  function angle(event) {
    const bounds = dial.getBoundingClientRect();
    return pointerAngle(event.clientX - bounds.left - bounds.width / 2,
      event.clientY - bounds.top - bounds.height / 2);
  }
  function paintDrag() {
    change(dialMinutes(drag.position));
    context(true);
    render();
  }
  function finishDrag(event) {
    if (!drag || (event && event.pointerId !== drag.id)) return;
    const id = drag.id;
    drag = null;
    dial.classList.remove('dragging');
    if (dial.hasPointerCapture(id)) dial.releasePointerCapture(id);
    context(false);
    render();
    persist();
  }
  function sync() {
    const active = Boolean(state.active), editing = isEditing(), stopwatch = (state.active || state.settings).mode === 'stopwatch';
    const locked = active || stopwatch;
    if (locked) {
      finishDrag();
      context(false);
    }
    dial.setAttribute('role', locked ? 'timer' : editing ? 'group' : 'slider');
    dial.tabIndex = locked || editing ? -1 : 0;
    dial.setAttribute('aria-label', stopwatch ? 'Tiempo transcurrido' : active ? 'Tiempo restante' : 'Duración en minutos');
    if (locked) dial.removeAttribute('aria-describedby');
    else dial.setAttribute('aria-describedby', 'dial-help');
    for (const [key, value] of Object.entries({
      valuemin: Math.min(DIAL_MIN, state.settings.minutes), valuemax: Math.max(DIAL_MAX, state.settings.minutes),
      valuenow: state.settings.minutes, valuetext: `${state.settings.minutes} minutos`
    })) {
      if (locked || editing) dial.removeAttribute(`aria-${key}`);
      else dial.setAttribute(`aria-${key}`, String(value));
    }
    dial.classList.toggle('editing', editing);
    if (stopwatch) return 0;
    return drag ? drag.position / 360 : Math.min(1, state.settings.minutes / DIAL_MAX);
  }
  function bind() {
    dial.addEventListener('pointerdown', (event) => {
      if (!available() || event.button !== 0 || event.isPrimary === false || drag) return;
      const bounds = dial.getBoundingClientRect(),
        radius = Math.hypot(event.clientX - bounds.left - bounds.width / 2,
          event.clientY - bounds.top - bounds.height / 2);
      // 44 px annulus, independent of the thin visual stroke.
      if (Math.abs(radius - bounds.width * 112 / 240) > 22) return;
      event.preventDefault();
      clearTimeout(saveTimer);
      drag = { ...beginDialDrag(angle(event), state.settings.minutes), id: event.pointerId };
      dial.classList.add('dragging');
      dial.focus({ preventScroll: true });
      // Synthetic verification events do not have an active native pointer.
      if (event.isTrusted) dial.setPointerCapture(event.pointerId);
      paintDrag();
    });
    dial.addEventListener('pointermove', (event) => {
      if (!drag || event.pointerId !== drag.id || !available()) return;
      event.preventDefault();
      drag = { ...moveDialDrag(drag, angle(event)), id: drag.id };
      paintDrag();
    });
    for (const type of ['pointerup', 'pointercancel', 'lostpointercapture'])
      dial.addEventListener(type, finishDrag);
    dial.addEventListener('wheel', (event) => {
      if (!available() || drag || event.ctrlKey || event.metaKey) return;
      event.preventDefault();
      const now = performance.now();
      if (now - lastWheel > 180) wheelRemainder = 0;
      lastWheel = now;
      const delta = Math.abs(event.deltaY) >= Math.abs(event.deltaX) ? event.deltaY : event.deltaX;
      const next = wheelStep(wheelRemainder, delta, event.deltaMode);
      wheelRemainder = next.remainder;
      if (!next.step) return;
      if (change(keyboardMinutes(state.settings.minutes, next.step > 0 ? 'ArrowUp' : 'ArrowDown'))) {
        context(true); render(); delayedSave();
      }
    }, { passive: false });
    dial.addEventListener('keydown', (event) => {
      if (!available() || drag || event.metaKey || event.ctrlKey || event.altKey || event.target !== dial) return;
      if (event.key === 'Enter' || event.key === ' ') {
        event.preventDefault(); event.stopPropagation(); edit(); return;
      }
      const minutes = keyboardMinutes(state.settings.minutes, event.key, event.shiftKey);
      if (minutes === null) return;
      event.preventDefault(); event.stopPropagation();
      if (change(minutes, event.shiftKey)) {
        context(true); render(); persist();
        clearTimeout(contextTimer);
        contextTimer = setTimeout(() => context(false), 650);
      }
    });
    $('clock').addEventListener('dblclick', edit);
    window.addEventListener('blur', () => finishDrag());
    window.addEventListener('pagehide', () => {
      finishDrag();
      if (saveTimer) { clearTimeout(saveTimer); persist(); }
    });
  }
  return { bind, sync };
}
