const checks=[],$=id=>document.getElementById(id);
function check(name,value){checks.push({name,passed:!!value});if(!value)throw Error(name);}
try {
 check('Wheel adjustment survives a fresh native web view and disk reload',deepWork.state.settings.minutes===50&&!deepWork.state.active&&$('clock').textContent==='50:00');
 check('Restored value controls ARIA and the ready arc',$('dial').getAttribute('aria-valuenow')==='50'&&Math.abs(Number($('dial').style.getPropertyValue('--p'))-50/180)<.001);
 return {passed:true,checks};
}catch(error){return {passed:false,checks,error:String(error)};}
