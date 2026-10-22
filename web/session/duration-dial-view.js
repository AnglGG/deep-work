import { $ } from '../shared/dom.js';
import { beginDialDrag, moveDialDrag, dialMinutes, pointerAngle, wheelStep,
  keyboardMinutes, durationHaptic, DIAL_MAX, DIAL_END } from './duration-dial.js';

export function createDurationDial({ state, isEditing, edit, render, persist, setMinutes, haptic, presentation, isLocked = () => false }) {
  const dial = $('dial');
  let lastMinutes = null;
  let drag = null, wheelRemainder = 0, lastWheel = 0, saveTimer, contextTimer;
  function available() { return !isLocked() && !state.active && state.settings.mode !== 'stopwatch' && !isEditing(); }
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
    if (!setMinutes(minutes)) return false;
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
    const id = drag.id, from = drag.position;
    drag = null;
    presentation.grip(false);
    dial.classList.remove('dragging');
    if (dial.hasPointerCapture(id)) dial.releasePointerCapture(id);
    context(false);
    render();
    presentation.settle(from, state.settings.minutes * 2);
    persist();
  }
  function sync() {
    const active = Boolean(state.active), editing = isEditing(), stopwatch = (state.active || state.settings).mode === 'stopwatch';
    const locked = active || stopwatch || isLocked();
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
      valuemin: 1, valuemax: Math.max(DIAL_MAX, state.settings.minutes),
      valuenow: state.settings.minutes, valuetext: `${state.settings.minutes} minutos`
    })) {
      if (locked || editing) dial.removeAttribute(`aria-${key}`);
      else dial.setAttribute(`aria-${key}`, String(value));
    }
    dial.classList.toggle('editing', editing);
    if (!drag && lastMinutes !== state.settings.minutes) presentation.rotate(state.settings.minutes * 2);
    lastMinutes = state.settings.minutes;
    if (stopwatch) return 0;
    return Math.min(1, drag ? drag.position / 360 : state.settings.minutes / DIAL_END);
  }
  function bind() {
    dial.addEventListener('pointerdown', (event) => {
      if (!available() || event.button !== 0 || event.isPrimary === false || drag) return;
      const bounds = dial.getBoundingClientRect(),
        radius = Math.hypot(event.clientX - bounds.left - bounds.width / 2,
          event.clientY - bounds.top - bounds.height / 2);
      // A 44px annulus follows the manufactured bezel, independent of its fine grooves.
      if (Math.abs(radius - bounds.width * .425) > 22) return;
      event.preventDefault();
      clearTimeout(saveTimer);
      drag = { ...beginDialDrag(angle(event), state.settings.minutes, presentation.interrupt()), id: event.pointerId };
      dial.classList.add('dragging', 'pointer-focus');
      presentation.grip(true);
      dial.focus({ preventScroll: true });
      // Synthetic verification events do not have an active native pointer.
      if (event.isTrusted) dial.setPointerCapture(event.pointerId);
      context(true);
      render();
    });
    dial.addEventListener('pointermove', (event) => {
      if (!drag || event.pointerId !== drag.id || !available()) return;
      event.preventDefault();
      const next = moveDialDrag(drag, angle(event));
      const moved = next.position !== drag.position;
      drag = { ...next, id: drag.id };
      if (!moved) return;
      presentation.rotate(drag.position);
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
      dial.classList.remove('pointer-focus');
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
    $('clock').addEventListener('click', edit);
    $('clock').addEventListener('dblclick', edit);
    dial.addEventListener('blur', () => dial.classList.remove('pointer-focus'));
    window.addEventListener('blur', () => finishDrag());
    window.addEventListener('pagehide', () => {
      finishDrag();
      if (saveTimer) { clearTimeout(saveTimer); persist(); }
    });
  }
  return { bind, sync };
}
