const checks=[],wait=ms=>new Promise(r=>setTimeout(r,ms));
function check(name,value){checks.push({name,passed:Boolean(value)});if(!value)throw Error(name);}
try {
  await wait(150);
  check('Old review recovers to preparation',deepWork.state.active===null);
  const record=deepWork.state.sessions[0];
  check('Old review is finalized once by ID',deepWork.state.sessions.filter(s=>s.id===record.id).length===1&&record.result==='Nota final');
  check('Legacy rating interruptions note and unknown metadata survive native restart',record.quality===2&&record.interruptions===4&&record.legacyExtra.keep&&JSON.parse(deepWork.exportText()).sessions.some(s=>s.id===record.id&&s.quality===2&&s.interruptions===4&&s.result==='Nota final'&&s.legacyExtra.keep));
  deepWork.tick();deepWork.command('finish');await wait(100);
  check('Repeated recovery cannot duplicate history',deepWork.state.sessions.filter(s=>s.id===record.id).length===1);
  return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
