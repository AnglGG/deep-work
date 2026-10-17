const checks=[];
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw new Error(name);}
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const $=id=>document.getElementById(id);
try {
  window.webkit.messageHandlers.verifyLifecycle.postMessage('compact');await wait(250);
  $('progress-tab').click();
  check('Compact progress has no horizontal overflow',document.documentElement.scrollWidth<=innerWidth&&$('progress-view').scrollWidth<=$('progress-view').clientWidth);
  const remove=document.querySelector('.delete-session');
  remove?.scrollIntoView({block:'nearest'});
  check('Compact history delete can be scrolled into view',remove&&remove.getBoundingClientRect().right<=innerWidth&&remove.getBoundingClientRect().bottom<=$('status-bar').getBoundingClientRect().top);
  check('Goal marker fits within chart',document.querySelector('.goal-line').getBoundingClientRect().right<=$('chart').getBoundingClientRect().right);
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
