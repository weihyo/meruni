// Time the actual host call, including construction of the Node result.
// Pass a previously built .node file to interleave a baseline in the same process.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import { observe } from './observations.mjs';

const require = createRequire(import.meta.url);
const { parse, render: current } = require('../zig-out/lib/meruni_native.node');
const engines = process.argv[2] ? [require(resolve(process.argv[2])).render, current] : [current];
const fixture = name => readFileSync(new URL('../fixtures/' + name + '.mmd', import.meta.url), 'utf8');

function grouped(n) {
  const side = name => Array.from({ length: n }, (_, i) => name + i).join(' & ');
  const a = side('A'), b = side('B');
  return ['flowchart LR', 'subgraph Producer', a, 'end', 'subgraph Consumer', b, 'end',
    a + ' --> ' + b].join('\n');
}

function chains(n) {
  const links = (a, b) => Array.from({ length: n }, (_, i) => a + i + ' --> ' + b + i).join('\n');
  return ['flowchart LR', 'subgraph Producers', 'direction TD', links('A', 'X'), 'end',
    'subgraph Consumers', 'direction TD', links('B', 'Y'), 'end', links('X', 'B')].join('\n');
}

const dense = 'A & B & C & D & E & F & G & H --> S & T & U & V & W & X & Y & Z';
for (const [name, batch, input, columns] of [
  ['request', 500, fixture('request')],
  ['mixed', 60, fixture('flow-subgraph-mixed-nested')],
  ['plain4', 10, fixture('flow-multi-4x4')],
  ['plain8', 5, 'flowchart LR\n' + dense],
  ['plain8TD', 5, 'flowchart TD\n' + dense],
  ['group4', 3, grouped(4)],
  ['group8', 1, grouped(8)],
  ['group8-80', 1, grouped(8), 80],
  ['group8-1', 1, grouped(8), 1],
  ['nested16', 1, chains(16)],
]) {
  const options = columns === undefined ? {} : { columns };
  const results = engines.map(fn => fn(input, options));
  // Don't report a fast error as a successful optimization.
  const actual = results.at(-1);
  if (name === 'group8-1') assert.equal(actual.error?.code, 'no_fit');
  else assert.ok(!actual.error && actual.width <= (columns ?? Infinity), name);
  if (engines.length > 1) {
    const baseline = results[0];
    if (actual.error) assert.ok(['too_wide', 'no_fit'].includes(baseline.error?.code), name);
    else assert.deepEqual(observe(actual, input), typeof baseline.lines[0] === 'string'
      ? baseline : observe(baseline, input), name);
  }
  const times = engines.map(() => []);
  for (let round = 0; round < 13; round++) {
    for (let j = 0; j < engines.length; j++) {
      const k = (j + round) % engines.length;
      const fn = engines[k];
      let last;
      const start = performance.now();
      for (let run = 0; run < batch; run++) last = fn(input, options);
      const elapsed = (performance.now() - start) / batch;
      assert.deepEqual(last, results[k], name);
      if (round >= 2) times[k].push(elapsed);
    }
  }
  const rows = results.map((r, i) => ({
    engine: i === engines.length - 1 ? 'current' : 'baseline',
    size: r.error?.code ?? (r.width + 'x' + r.lines.length),
    medianMs: +times[i].sort((a, b) => a - b)[5].toFixed(4),
  }));
  console.log(JSON.stringify({ name, batch, rows }));
}

function median(fn, verify) {
  const times = [];
  for (let i = 0; i < 15; i++) {
    const start = performance.now();
    let last;
    for (let j = 0; j < 100; j++) last = fn();
    times.push((performance.now() - start) / 100);
    verify(last);
  }
  return +times.sort((a, b) => a - b)[7].toFixed(4);
}

for (const name of ['sequence', 'eval/class-compiler-ir']) {
  const input = fixture(name);
  const doc = parse(input);
  const views = [120, 40, 80, 120].map(columns => ({ columns }));
  const expected = views.map(view => current(input, view));
  assert.ok(expected.every(frame => !frame.error));
  const layout = doc.layout(views[1]);
  const check = (actual, target) => assert.deepEqual(actual, target, name);
  const parseClose = median(() => {
    const d = parse(input);
    d.close();
    return d;
  }, d => assert.equal(d.layout().error.code, 'invalid_argument'));
  const layoutClose = median(() => {
    const l = doc.layout(views[1]);
    const size = l.size();
    l.close();
    return size;
  }, size => check(size, layout.size()));
  const paintAndConvert = median(() => layout.render(), frame => check(frame, expected[1]));
  const reparse = median(() => views.map(view => current(input, view)), batch => check(batch, expected));
  const reuse = median(() => views.map(view => doc.render(view)), batch => check(batch, expected));
  console.log(JSON.stringify({ name, medianMs: { parseClose, layoutClose, paintAndConvert, reparse, reuse },
    bytes: { diagram: doc.memory(), layout: layout.memory() } }));
  layout.close();
  doc.close();
}
