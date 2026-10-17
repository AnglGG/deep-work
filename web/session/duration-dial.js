// Physical dial rules; the text editor retains the wider 1–1440 minute range.
export const DIAL_MIN = 5;
export const DIAL_MAX = 180;
const clamp = (value, min, max) => Math.max(min, Math.min(max, value));
export const dialMinutes = (angle) => clamp(Math.round(angle / 10) * 5, DIAL_MIN, DIAL_MAX);
export const pointerAngle = (x, y) => (Math.atan2(x, -y) * 180 / Math.PI + 360) % 360;
export function beginDialDrag(angle, minutes) {
  // At twelve o'clock, grab the end nearest the current duration.
  const position = angle < 5 && minutes >= 90 ? 360 : clamp(angle, 10, 360);
  return { previous: angle, position };
}
export function moveDialDrag(drag, angle) {
  const delta = (angle - drag.previous + 540) % 360 - 180;
  // Clamp each sample, so reversing at a stop responds immediately.
  return { previous: angle, position: clamp(drag.position + delta, 10, 360) };
}
export function wheelStep(remainder, delta, mode = 0) {
  const pixels = delta * (mode === 1 ? 16 : mode === 2 ? 40 : 1);
  // At most one step per event, even for a notched wheel or a large gesture.
  const accumulated = remainder + clamp(pixels, -40, 40);
  const step = Math.abs(accumulated) >= 40 ? -Math.sign(accumulated) : 0;
  return { step, remainder: step ? accumulated + step * 40 : accumulated };
}
export function keyboardMinutes(minutes, key, shift = false) {
  if (key === 'Home') return DIAL_MIN;
  if (key === 'End') return DIAL_MAX;
  const direction = { ArrowUp: 1, ArrowRight: 1, ArrowDown: -1, ArrowLeft: -1 }[key];
  return direction ? clamp(minutes + direction * (shift ? 1 : 5), DIAL_MIN, DIAL_MAX) : null;
}
export function durationHaptic(previous, minutes, fine = false) {
  if (previous === minutes || (fine && minutes % 5 !== 0)) return null;
  return [25, 45, 60, 90].includes(minutes) ? 'detent' : 'step';
}
