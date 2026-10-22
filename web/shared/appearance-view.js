import { $ } from './dom.js';

export function bindAppearance({ state, changeAppearance }) {
  const select = $('appearance-choice');
  select.value = state.settings.appearance;
  select.addEventListener('change', () => {
    if (!['system', 'light', 'dark'].includes(select.value)) return;
    changeAppearance(select.value);
  });
}
