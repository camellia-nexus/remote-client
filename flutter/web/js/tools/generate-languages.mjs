import { readFile, writeFile } from 'node:fs/promises';

const output = new URL('../src/core/languages.generated.json', import.meta.url);
const tables = {};
for (const language of ['en', 'cn', 'tw']) {
  const source = await readFile(new URL(`../../../../src/lang/${language}.rs`, import.meta.url), 'utf8');
  const entries = [...source.matchAll(/\(\s*("(?:[^"\\]|\\.)*")\s*,\s*("(?:[^"\\]|\\.)*")\s*\)/gs)]
    .map((match) => [JSON.parse(match[1]), JSON.parse(match[2])]);
  if (entries.length === 0) throw new Error(`No translations found in ${language}.rs`);
  tables[language] = Object.fromEntries(entries.sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0));
}
const generated = `${JSON.stringify(tables, null, 2)}\n`;
if (process.argv.includes('--check')) {
  if (await readFile(output, 'utf8') !== generated) {
    throw new Error('Web language catalogs differ from src/lang; run npm run generate:lang.');
  }
} else {
  await writeFile(output, generated);
}
