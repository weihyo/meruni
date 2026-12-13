import { spawnSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
import { dirname, resolve } from 'node:path';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const [refPath, cli] = process.argv.slice(2);
if (!refPath || !cli) throw new Error('Usage: node scripts/probe-combinations.mjs <lovely-mermaid/dist/index.js> <meruni>');
const absolute = resolve(refPath);
const pkg = JSON.parse(readFileSync(resolve(dirname(absolute), '..', 'package.json'), 'utf8'));
assert.equal(pkg.name, 'lovely-mermaid');
assert.equal(pkg.version, '0.3.3');
const { render } = await import(pathToFileURL(absolute));
const cases = [];
const add = (prefix, name, s) => cases.push([prefix, name, s]);

for (const direction of ['LR','RL','TD','BT']) {
  for (const op of ['-->','---','-.->','==>','<-->','<--','o---','---o','x---','---x','o--x','x==o']) {
    add('flow', `${direction} ${op}`, `flowchart ${direction}\nA ${op} B`);
    add('flow-label', `${direction} ${op}`, `flowchart ${direction}\nA ${op}|"résumé"| B`);
  }
  for (const op of ['<|--','--|>','<|..','..|>','*--','--*','o--','--o','<--','-->','<..','..>','--','..']) {
    add('class', `${direction} ${op}`, `classDiagram\ndirection ${direction}\nA "1" ${op} "0..*" B : meets`);
  }
}
for (const left of ['||','|o','o|','}o','o{','}|','|{']) {
  for (const right of ['||','|o','o|','}o','o{','}|','|{']) {
    for (const line of ['--','..']) add('er', left+line+right, `erDiagram\nA ${left}${line}${right} B : owns`);
  }
}
for (const op of ['-->>','->>','--x','-x','--)','-)','-->','->']) {
  for (const target of ['A','B']) {
    add('seq', op+target, `sequenceDiagram\nparticipant A\nparticipant B\nA${op}${target}: hello`);
  }
}
for (const marker of ['loop','alt','opt','par','critical','break','box','rect']) {
  add('seq', marker, `sequenceDiagram\n${marker} group\nA->>B: hello\nend`);
}
const outcomes = {};
import { observe } from './observations.mjs';
for(const [family,id,source] of cases) {
  const r = render(source);
  let row = outcomes[family] ??= {total:0, clean:0, refused:[], differs:0};
  row.total++;
  if(!r || r.warnings.length) continue;
  row.clean++;
  const p=spawnSync(resolve(cli),['--json'],{input:source,encoding:'utf8'});
  const result=JSON.parse(p.stdout);
  assert.equal(result.protocol_version, 2);
  const meruni=observe(result.frame ?? result, source);
  if(meruni.error) {
    row.refused.push([id, meruni.error.code]);
    continue;
  }
  assert.deepEqual(meruni.warnings, [], `${family} ${id}`);
  const spans = meruni.spans.flat();
  const labels = spans.filter(([, role]) => role === 'edgeLabel').map(([text]) => text);
  if (family === 'flow-label') assert.ok(labels.includes('résumé'), id);
  if (family === 'class') for (const item of ['1', '0..*', 'meets']) assert.ok(meruni.lines.some(line => line.includes(item)), id);
  if (family === 'er') assert.ok(meruni.lines.some(line => line.includes('owns')), id);
  if (family === 'seq') assert.ok([...labels, ...spans.map(([text]) => text)].includes('hello'), id);
  if(JSON.stringify(r.plain)!==JSON.stringify(meruni.lines)) row.differs++;
}
console.log(JSON.stringify(outcomes,null,2));
assert.ok(cases.length > 250);
for (const row of Object.values(outcomes)) {
  assert.equal(row.clean, row.total);
  assert.deepEqual(row.refused, []);
}
