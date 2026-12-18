// Measure final output, not the layout engine's internal score. Optional input:
// a local copy of Mermaid's docs/syntax directory (no network or npm packages).
import assert from 'node:assert/strict';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

import { observe } from './observations.mjs';
const { render } = createRequire(import.meta.url)('../zig-out/lib/meruni_native.node');
const fixtures = fileURLToPath(new URL('../fixtures/', import.meta.url));
const kinds = ['classDiagram', 'entityRelationshipDiagram', 'flowchart', 'gantt', 'gitgraph',
  'mindmap', 'pie', 'sequenceDiagram', 'stateDiagram', 'timeline', 'xyChart'];

function collectFixtures(dir, prefix = '') {
  const out = [];
  for (const entry of readdirSync(dir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
    const full = join(dir, entry.name);
    if (entry.isDirectory()) {
      out.push(...collectFixtures(full, prefix + entry.name + '/'));
    } else if (entry.name.endsWith('.mmd')) {
      out.push({ name: prefix + entry.name, source: readFileSync(full, 'utf8') });
    }
  }
  return out;
}

function examples(folder) {
  if (!folder) return collectFixtures(fixtures);
  return kinds.flatMap(kind => {
    const file = kind + '.md';
    const full = join(folder, file);
    if (!existsSync(full)) return [];
    const md = readFileSync(full, 'utf8');
    const blocks = md.matchAll(/^[ \t]*```mermaid-example[ \t]*\r?\n([\s\S]*?)^[ \t]*```[ \t]*\r?$/gm);
    return Array.from(blocks, m => ({
      name: file + ':' + md.slice(0, m.index).split('\n').length,
      source: m[1],
    }));
  });
}

function measure(cases, columns) {
  const stats = { columns, inputs: cases.length, rendered: 0, warned: 0, cells: 0,
    crossings: 0, bends: 0, legends: 0, errors: {} };
  for (const { name, source, natural } of cases) {
    const result = columns ? render(source, { columns }) : natural;
    if (!columns) {
      if (result.error) console.error(name, result.error.code);
      for (const notice of result.diagnostics ?? []) console.error(name, notice.message);
    }
    if (columns && natural.width <= columns) assert.deepEqual(result, natural, name);
    if (result.error) {
      const { code } = result.error;
      stats.errors[code] = (stats.errors[code] ?? 0) + 1;
      continue;
    }
    const { lines, spans, width, warnings, spanMetadata = [] } = observe(result, source);
    assert.ok(!columns || width <= columns, name);
    assert.equal(lines.length, spans.length, name);
    for (const { row, span } of spanMetadata) assert.ok(spans[row]?.[span], name);
    stats.rendered++;
    stats.warned += Number(warnings.length > 0);
    stats.cells += width * lines.length;
    for (const [i, row] of spans.entries()) {
      assert.equal(row.map(([s]) => s).join(''), lines[i], name);
      // Frame gates and label text are not wire crossings.
      for (const [s, role] of row) {
        if (role !== 'edge') continue;
        stats.crossings += s.match(/[╪╫]/gu)?.length ?? 0;
        stats.bends += s.match(/[┌┐└┘┏┓┗┛╮╯]/gu)?.length ?? 0;
      }
      if (/^\d+\. .+ (?:→|>|↔|[o×◄]?─[o×▶]?) .+: /.test(lines[i]) && row.some(([, role]) => role === 'edgeLabel')) {
        stats.legends++;
      }
    }
  }
  return stats;
}

// These graphs only contain single-cell BMP characters. Measure coordinates
// in the final output, not the internal rank or order chosen by the router.
function stability(label) {
  const stats = { label, inputs: 0, otherNodes: 0, moved: 0, maxDistance: 0 };
  function position(art, name) {
    const y = art.lines.findIndex(line => line.text.includes(name));
    assert.notEqual(y, -1, name);
    return [art.lines[y].text.indexOf(name), y];
  }
  for (const dir of ['LR', 'RL', 'TD', 'BT']) {
    for (let n = 4; n <= 12; n++) {
      const left = [...'ABCDEFGHIJKL'.slice(0, n)];
      const right = [...'NOPQRSTUVWXY'.slice(0, n)];
      const source = 'flowchart ' + dir + '; ' + left.join(' & ') + ' --> ' + right.join(' & ');
      const base = render(source);
      const changed = render(source.replace('A', 'A[' + label + ']'));
      assert.ok(!base.error && !changed.error, source);
      if (label.length === 1) assert.deepEqual(changed.lines.map(l => l.text), base.lines.map(l => l.text.replace('A', label)));
      stats.inputs++;
      for (const name of [...left.slice(1), ...right]) {
        const [x, y] = position(base, name);
        const [u, v] = position(changed, name);
        const distance = Math.abs(u - x) + Math.abs(v - y);
        stats.otherNodes++;
        stats.moved += Number(distance > 0);
        stats.maxDistance = Math.max(stats.maxDistance, distance);
      }
    }
  }
  return stats;
}

if (process.argv[2] === '--stability') {
  for (const label of ['Z', 'ZZ']) console.log(JSON.stringify(stability(label)));
} else {
  const inputs = examples(process.argv[2]);
  assert.ok(inputs.length > 0, 'no examples found');
  const cases = inputs.map(input => ({ ...input, natural: render(input.source) }));
  for (const columns of [null, 40, 60, 70, 80, 100, 120]) {
    console.log(JSON.stringify(measure(cases, columns)));
  }
}
