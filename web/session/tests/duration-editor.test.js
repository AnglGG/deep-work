const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createSessionView } = require('../../../web/session/session-view.js');

// A DOM/graphics double exercises the production editor without opening the app.
function fixture(t) {
  const globals = ['document', 'window', 'ResizeObserver', 'cancelAnimationFrame', 'devicePixelRatio'];
  const previous = globals.map(key => [key, Object.getOwnPropertyDescriptor(globalThis, key)]);
  t.after(() => previous.forEach(([key, descriptor]) => descriptor
    ? Object.defineProperty(globalThis, key, descriptor) : delete globalThis[key]));
  const timers = [];
  const schedule = globalThis.setTimeout;
  globalThis.setTimeout = (...args) => { const timer = schedule(...args); timers.push(timer); return timer; };
  t.after(() => { timers.forEach(clearTimeout); globalThis.setTimeout = schedule; });
  const painting = [];
  const mutations = [];
  const ctx = new Proxy({}, { get: (target, key) => target[key] ?? ((...args) => painting.push([key, ...args])) });
  const gl = new Proxy({}, { get: (_, key) => () => key === 'getShaderParameter' || key === 'getProgramParameter' ? true : 0 });
  class Element extends EventTarget {
    constructor(tag = 'span') {
      super(); this.tagName = tag; this.children = []; this.dataset = {}; this.attributes = {};
      this.value = ''; this.selectionStart = this.selectionEnd = 0; this.hidden = false;
      this.classList = { add() {}, remove() {}, toggle() {} };
      this.style = { setProperty: (key, value) => { this.style[key] = value; }, removeProperty: key => { delete this.style[key]; } };
    }
    set textContent(value) { mutations.push([this, 'text']); this.text = value; this.children = []; }
    get textContent() { return this.children.length ? this.children.map(child => typeof child === 'string' ? child : child.textContent).join('') : this.text ?? ''; }
    append(...children) { this.children.push(...children); }
    replaceChildren(...children) { mutations.push([this, 'children']); this.children = children; }
    setAttribute(key, value) { this.attributes[key] = value; }
    removeAttribute(key) { delete this.attributes[key]; }
    getAttribute(key) { return this.attributes[key]; }
    get childElementCount() { return this.children.length; }
    closest() { return null; }
    querySelector(tag) { return this.children.find(child => child.tagName === tag) ?? this.children.map(child => child.querySelector?.(tag)).find(Boolean); }
    focus() { document.activeElement = this; }
    select() { this.selectionStart = 0; this.selectionEnd = this.value.length; }
    getContext(type) { return type === '2d' ? ctx : gl; }
    hasPointerCapture() { return false; }
  }
  const elements = new Map();
  const $ = id => {
    if (!elements.has(id)) elements.set(id, new Element());
    return elements.get(id);
  };
  globalThis.document = Object.assign(new EventTarget(), {
    getElementById: $, createElement: tag => new Element(tag), body: new Element(),
    querySelectorAll: () => [], querySelector: () => null
  });
  globalThis.window = new EventTarget();
  globalThis.ResizeObserver = class { observe() {} };
  globalThis.cancelAnimationFrame = () => {};
  globalThis.devicePixelRatio = 1;
  $('dial-object').parentElement = $('dial');
  $('today-bar').parentElement = new Element();
  const state = { settings: { minutes: 45, mode: 'timer', dailyGoalMin: 240 }, active: null };
  let saves = 0, starts = 0, notice = '';
  const noop = () => {};
  const week = { amounts: Array(7).fill(0), byKind: { deep: { amounts: Array(7).fill(0) } } };
  const view = createSessionView({ state, totals: () => week, goalText: () => '',
    getSnapshot: () => ({ elapsed: 0, remaining: state.settings.minutes * 60000 }),
    refresh: () => view.renderClock(), recentObjectives: noop, renderMusic: noop, renderYouTube: noop,
    renderSoundControl: noop, renderProgress: noop, renderSoundSettings: noop,
    persist: () => saves++, setMode: noop, setMinutes: value => {
      if (state.active) return false;
      state.settings.minutes = value; return true;
    }, notify: value => { notice = value; }, start: () => starts++, haptic: noop });
  view.bindDuration();
  function key(target, key, options = {}) {
    const event = new Event('keydown', { cancelable: true });
    Object.assign(event, { key, ...options }); target.dispatchEvent(event);
  }
  function open() { $('clock').dispatchEvent(new Event('click')); return $('clock').querySelector('input'); }
  return { $, state, view, week, painting, mutations, key, open, get saves() { return saves; }, get starts() { return starts; }, get notice() { return notice; } };
}

test('direct editor repaints segments and cursor without changing settings before confirmation', t => {
  const f = fixture(t), input = f.open();
  assert.equal(f.$('clock').style.opacity, '0');
  assert.equal(input.value, '45');
  assert.deepEqual([input.selectionStart, input.selectionEnd], [0, 2]);
  assert.ok(f.painting.some(([op, label]) => op === 'fillText' && label === 'MIN'));
  assert.ok(f.painting.some(([op, , , width]) => op === 'fillRect' && width === 3), 'visible caret');
  f.painting.length = 0;
  input.selectionStart = input.selectionEnd = 1; input.dispatchEvent(new Event('select'));
  assert.equal(f.painting.filter(([op]) => op === 'fillRect').length, 1, 'moving selection repaints just the caret');
  f.painting.length = 0;
  input.value = '37'; input.selectionStart = input.selectionEnd = 1;
  input.dispatchEvent(new Event('input'));
  assert.ok(f.painting.some(([op]) => op === 'lineTo'), 'segments remain painted while typing');
  assert.equal(f.state.settings.minutes, 45); assert.equal(f.saves, 0);
  f.key(input, 'Enter');
  assert.equal(f.state.settings.minutes, 37); assert.equal(f.saves, 1);
  assert.equal(f.view.isEditing(), false);
  assert.equal(f.$('clock').textContent, '37:00');
});

test('editor retains Escape, fine/coarse arrows, limits, blur and Command+Enter', t => {
  const f = fixture(t);
  let input = f.open(); input.value = '99'; f.key(input, 'Escape');
  assert.equal(f.state.settings.minutes, 45); assert.equal(f.saves, 0);
  input = f.open(); f.key(input, 'ArrowUp'); assert.equal(input.value, '46');
  f.key(input, 'ArrowDown', { shiftKey: true }); assert.equal(input.value, '41');
  input.value = '1440'; f.key(input, 'ArrowUp'); assert.equal(input.value, '1440');
  input.value = '1'; f.key(input, 'ArrowDown'); assert.equal(input.value, '1');
  input.dispatchEvent(new Event('blur')); assert.equal(f.state.settings.minutes, 1);
  for (const value of ['', '0', '-1', '1.5', '1441', '1e2']) {
    input = f.open(); input.value = value; input.dispatchEvent(new Event('input')); f.key(input, 'Enter');
    assert.equal(f.state.settings.minutes, 1); assert.match(f.notice, /1 y 1440/);
  }
  input = f.open(); input.value = '1440'; f.key(document, 'Enter', { metaKey: true });
  assert.equal(f.state.settings.minutes, 1440); assert.equal(f.starts, 1);
});

test('editor stays unavailable during running, paused sessions and stopwatch preparation', t => {
  const f = fixture(t);
  for (const phase of ['running', 'paused']) {
    f.state.active = { phase, mode: 'timer', targetMs: 2700000 };
    f.view.editDuration(); assert.equal(f.view.isEditing(), false);
  }
  f.state.active = null; f.state.settings.mode = 'stopwatch';
  f.view.editDuration(); assert.equal(f.view.isEditing(), false); assert.equal(f.saves, 0);
});


test('unchanged paused clock preserves text and daily summary nodes across repeated refreshes', t => {
  const f = fixture(t);
  f.state.active = { phase: 'paused', mode: 'timer', kind: 'deep', targetMs: 2700000 };
  f.view.renderClock();
  const targets = ['clock', 'dial-label', 'today-text'].map(f.$);
  const summary = [...f.$('today-text').children];
  f.mutations.length = 0;
  for (let i = 0; i < 120; i++) f.view.renderClock();
  const counts = targets.map(node => f.mutations.filter(([target]) => target === node).length);
  console.log('front3: 120 paused refreshes, clock/label/today mutations:', counts);
  assert.deepEqual(counts, [0, 0, 0]);
  assert.deepEqual(f.$('today-text').children, summary);
  f.view.renderClock({ elapsed: 61000, remaining: 2639000 });
  assert.equal(f.$('clock').textContent, '43:59', 'fresh snapshot is reflected immediately');
  f.state.active.phase = 'running';
  f.state.active.kind = 'shallow';
  f.view.renderClock({ elapsed: 61000, remaining: 2639000 });
  assert.equal(f.$('dial-label').textContent, 'quedan · superficial');
  f.week.amounts[6] = 120000; f.week.byKind.deep.amounts[6] = 60000;
  f.view.renderClock({ elapsed: 61000, remaining: 2639000 });
  assert.equal(f.$('today-text').textContent, 'Hoy 1 min profundo2 min total');
  assert.notEqual(f.$('today-text').children[1], summary[1]);
});
