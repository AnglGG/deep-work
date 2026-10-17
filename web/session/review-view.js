import { $ } from '../shared/dom.js';
import { recordFormat } from '../shared/format.js';
export function createReviewView(state) {
  function showReview() {
    if ($('review').open) return;
    const activeSession = state.active;
    $('continue-working').hidden = activeSession.elapsedMs >= activeSession.targetMs;
    $('result').value = activeSession.reviewDraft || '';
    $('review-time').textContent =
      `${recordFormat(activeSession.elapsedMs)}${activeSession.objective ? ` en «${activeSession.objective}»` : ' de deep work'}${activeSession.interruptions ? ` · ${activeSession.interruptions} ${activeSession.interruptions === 1 ? 'distracción' : 'distracciones'}` : ''}.`;
    $('review').showModal();
    $('result').focus();
  }
  function bind({ saveReview, discardReview, continueWorking, persist }) {
    $('review-form').addEventListener('submit', (event) => {
      event.preventDefault();
      saveReview(Number(event.submitter?.value));
    });
    $('review').addEventListener('cancel', (event) => event.preventDefault());
    $('discard').addEventListener('click', discardReview);
    $('continue-working').addEventListener('click', continueWorking);
    $('result').addEventListener('input', () => {
      if (state.active?.phase === 'review') {
        state.active.reviewDraft = $('result').value;
        persist();
      }
    });
  }

  return { showReview, bind };
}
