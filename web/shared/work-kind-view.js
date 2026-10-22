import { workKinds, workKind } from './work-kinds.js';

// Corrections use a native select, shared by the saved confirmation and history.
export function kindSelect(value, label, change) {
  const select = document.createElement('select');
  select.className = 'kind-correction';
  select.setAttribute('aria-label', label);
  select.replaceChildren(...workKinds.map(kind => Object.assign(document.createElement('option'), {
    value: kind.id, textContent: kind.label
  })));
  select.value = workKind(value).id;
  select.addEventListener('change', async () => {
    const restoreFocus = document.activeElement === select;
    select.disabled = true;
    try { if (!await change(select.value, restoreFocus)) select.value = workKind(value).id; else value = select.value; }
    finally {
      select.disabled = false;
      if (restoreFocus && select.isConnected) select.focus({ preventScroll: true });
    }
  });
  return select;
}
