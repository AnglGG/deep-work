import { $ } from './dom.js';
export function createNoticeView({ persist, render }) {
  let undoTimer, undoAction;
  function clearUndo() {
    clearTimeout(undoTimer);
    undoAction = null;
  }

  function notify(message) {
    clearUndo();
    $('storage-status').textContent = message;
  }

  function offerUndo(message, restore, { persists = false } = {}) {
    notify(message + ' ');
    undoAction = restore;
    const button = document.createElement('button');
    button.id = 'undo';
    button.type = 'button';
    button.textContent = 'Deshacer';
    button.addEventListener('click', () => {
      const action = undoAction;
      notify('');
      if (action) {
        const finish = restored => {
          if (restored === false) return;
          if (!persists) persist();
          render();
        };
        const result = action();
        if (result?.then) result.then(finish);
        else finish(result);
      }
    });
    $('storage-status').append(button);
    undoTimer = setTimeout(() => {
      notify('');
    }, 8000);
  }
  return { clearUndo, notify, offerUndo };
}
