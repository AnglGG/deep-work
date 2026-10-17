import {$} from '../shared/dom.js';
import {recordFormat} from '../shared/format.js';
export function createReviewView(state) {
function showReview(){if($('review').open)return;const a=state.active;$('continue-working').hidden=a.elapsedMs>=a.targetMs;$('result').value=a.reviewDraft||'';$('review-time').textContent=`${recordFormat(a.elapsedMs)}${a.objective?` en «${a.objective}»`:' de deep work'}${a.interruptions?` · ${a.interruptions} ${a.interruptions===1?'distracción':'distracciones'}`:''}.`;$('review').showModal();$('result').focus();}
return {showReview};
}
