// OPTIONAL Node PDF-to-text helper for tools/Import-KnowledgeBase.ps1 -UseNode
// Needs the open-source package "pdf-parse" (MIT). Get FOSS approval BEFORE installing:
//   cd tools\node
//   npm.cmd install --no-audit --no-fund pdf-parse@1.1.1
// Usage: node.exe tools\node\pdf-to-text.mjs <in.pdf> <out.txt>
// Writes UTF-8 text with "=== Page N ===" markers (same format as the built-in .NET extractor).
import { createRequire } from 'node:module';
import { readFileSync, writeFileSync } from 'node:fs';
const require = createRequire(import.meta.url);
let pdf;
try { pdf = require('pdf-parse/lib/pdf-parse.js'); }
catch (e) { console.error('pdf-parse is not installed in tools/node (needs FOSS approval, then: npm.cmd install pdf-parse@1.1.1)'); process.exit(4); }
const [, , inPath, outPath] = process.argv;
if (!inPath || !outPath) { console.error('usage: node pdf-to-text.mjs <in.pdf> <out.txt>'); process.exit(2); }
let n = 0;
const pagerender = async (page) => {
  const tc = await page.getTextContent({ normalizeWhitespace: true });
  let lastY, out = '';
  for (const it of tc.items) {
    const y = it.transform[5];
    if (lastY !== undefined && Math.abs(y - lastY) > 1) out += '\n';
    out += it.str; lastY = y;
  }
  return '\n=== Page ' + (++n) + ' ===\n' + out + '\n';
};
const data = await pdf(readFileSync(inPath), { pagerender });
writeFileSync(outPath, data.text.trim() + '\n', 'utf8');
console.log(`[pdf-to-text] ${data.numpages} pages, ${data.text.length} chars`);
