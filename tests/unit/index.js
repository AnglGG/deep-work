// Node resolves an explicitly supplied directory through its index.
// Discover every test so adding a file cannot silently omit its coverage.
const fs = require('node:fs');
for (const file of fs.readdirSync(__dirname).filter(name => name.endsWith('.test.js')).sort()) {
  require('./' + file);
}
