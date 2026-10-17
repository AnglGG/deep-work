const vm = require('node:vm');
const fs = require('node:fs');
const source = fs.readFileSync(new URL('../../web/app.js', `file://${__filename}`), 'utf8');
function characterize(names, state = {settings:{minutes:45,dailyGoalMin:180},sessions:[],active:null}) {
  const context = vm.createContext({state, Date, Math, Set, STEPS:[25,45,60,90]});
  for (const name of names) {
    let start = source.indexOf(`function ${name}(`);
    if (source.slice(start - 6, start) === 'async ') start -= 6;
    const lineEnd = source.indexOf('\n', start);
    const first = source.slice(start, lineEnd);
    const balanced = (first.match(/\{/g)||[]).length === (first.match(/\}/g)||[]).length;
    const end = balanced ? lineEnd : source.indexOf('\n}', lineEnd) + 2;
    vm.runInContext(source.slice(start, end), context);
  }
  return context;
}
module.exports = {characterize};
