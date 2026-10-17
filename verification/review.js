const checks=[];
function check(name,condition){checks.push({name,passed:Boolean(condition)});if(!condition)throw new Error(name);}
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const $=id=>document.getElementById(id);
try {
  window.webkit.messageHandlers.verifyLifecycle.postMessage('compact');await wait(250);
  $('finish').click();
  const box=$('review').getBoundingClientRect();
  check('Compact review fits viewport',$('review').open&&box.left>=0&&box.right<=innerWidth&&box.top>=0&&box.bottom<=innerHeight);
  check('Compact review actions are visible',!$('continue-working').hidden&&$('discard').getBoundingClientRect().bottom<=box.bottom);
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
