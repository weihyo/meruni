// Compare real CLI results with independent, checked-in snapshots.
// Verification never regenerates its own expected output.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { readFileSync, readdirSync } from 'node:fs';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const cli = fileURLToPath(new URL('../zig-out/bin/meruni', import.meta.url));
import { observe } from '../scripts/observations.mjs';
const { render, parse } = createRequire(import.meta.url)('../zig-out/lib/meruni_native.node');
const fixtures = new URL('../fixtures/', import.meta.url);
const read = name => readFileSync(new URL(name, fixtures), 'utf8');
const names = ['diagrams.txt', 'syntax.txt'].flatMap(file => read(file).trim().split(/\s+/));
const covered = new Set();

function run(input, ...args) {
  const child = spawnSync(cli, args, { input, encoding: 'utf8' });
  if (child.error) throw child.error;
  return child;
}

function snapshot(source, width, name) {
  const file = `cli-${name}.json`;
  const expected = JSON.parse(read(file));
  const child = run(source, '--json', '--columns', String(width));
  assert.equal(child.status, expected.error ? 2 : 0, file);
  assert.equal(child.stderr, '', file);
  const reply = JSON.parse(child.stdout);
  assert.equal(reply.protocol_version, 2, file);
  const native = render(source, { columns: width });
  const { protocol_version, ...baseline } = expected;
  assert.equal(protocol_version, 1, file);
  if (baseline.error) {
    assert.equal(baseline.error.code, 'too_wide', file);
    assert.deepEqual(reply.error, { stage: 'layout', code: 'no_fit', columns: width, message: baseline.error.message }, file);
    assert.deepEqual(native, { error: reply.error }, file);
  } else {
    assert.deepEqual(native, reply.frame, file);
    assert.deepEqual(observe(reply.frame, source), baseline, file);
  }
  covered.add(file);
  return reply.frame;
}

// Pin the alternatives as well as the rejections: relieving one column
// of pressure can remove padding, fold a label, or pack several tracks.
const reflow = new Map(Object.entries({
  pie: 36, er: 14, mindmap: 10, 'flow-merge': 20, 'flow-chain': 54,
  'flow-feedback': 35, 'pie-fractions': 42, 'flow-subgraph-links': 31,
  'flow-metadata': 21, 'mindmap-labels': 25, 'pie-label-cleanup': 56,
  'flow-v2-shapes': 9, 'flow-multi-endpoints': 35, 'flow-multi-styled': 31,
  'flow-multi-dense': 19, 'flow-multi-4x4': 21, 'state-cross-mixed': 20,
  'er-encoded-attributes': 20, 'flow-han-link': 25, 'flow-label-markup': 25,
  'flow-unicode': 32, 'flow-edge-steps': 31, 'er-groups': 53,
  'timeline-label-cleanup': 34, 'class-metadata-identifiers': 23, 'state-metadata-nested': 28,
}));
function content(result) {
  return observe(result, '').spans.flat().filter(([, role]) => ['text', 'edgeLabel', 'title'].includes(role))
    .flatMap(([text]) => [...text.replaceAll(/\s/g, '')]).sort();
}

for (const name of names) {
  const input = read(name + '.mmd');
  const expected = snapshot(input, 120, name);
  snapshot(input, 1, name + '-narrow');

  // Natural width and an exact fit must preserve every span and link.
  assert.deepEqual(render(input), expected, name);
  assert.deepEqual(render(input, { columns: expected.width }), expected, name);
  const narrower = render(input, { columns: expected.width - 1 });
  if (reflow.has(name)) {
    assert.equal(narrower.width, reflow.get(name), name);
    assert.ok(narrower.width < expected.width, name);
    assert.deepEqual(content(narrower), content(expected), name);
    assert.deepEqual(narrower.diagnostics, expected.diagnostics, name);
    assert.deepEqual(narrower.styles, expected.styles, name);
    reflow.delete(name);
  } else {
    assert.equal(narrower.error?.code, 'no_fit', name);
    assert.ok(!('lines' in narrower), name);
  }
}
assert.equal(reflow.size, 0);
// The same declaration IDs must survive retries, geometry queries and
// closing the source handle. Each conversion yields an independent value.
const sample = 'flowchart LR; A[同名]:::hot --> B[同名]; click A "/left"; classDef hot stroke:red';
const doc = parse(sample);
const nodes = doc.elements().filter(e => e.kind === 'node');
assert.equal(doc.elementsAt(Buffer.byteLength(sample.slice(0, sample.indexOf('同名'))))[0].id, nodes[0].id);
assert.equal(doc.layout({ rows: 1 }).error.code, 'no_fit');
assert.equal(doc.layout({ limits: { max_candidates: 0 } }).error.resource, 'candidates');
const layout = doc.layout();
assert.deepEqual(doc.render(), render(sample));
doc.close();
doc.close();
assert.equal(doc.layout().error.code, 'invalid_argument');
const frame = layout.render();
assert.deepEqual(layout.size(), { width: frame.width, height: frame.height });
for (const { id } of nodes) {
  const { rect } = layout.element(id).regions.find(r => r.role === 'text');
  assert.deepEqual(layout.hitTest(rect.x + 1, rect.y).ids, [id]);
}
assert.equal(layout.element(123456), null);
assert.equal(layout.render({ limits: { max_output_bytes: 1 } }).error.resource, 'output_bytes');
assert.deepEqual(layout.render(), frame);
layout.close();
layout.close();
assert.equal(layout.render().error.code, 'invalid_argument');
assert.equal(frame.styles[0].href, '/left');
for (const options of [{ rows: NaN }, { rows: -1 }, { columns: 2 ** 32 }, { columns: 1.25 },
  { rows: Infinity }, { cols: 20 }, { typo: undefined }, { columns: null }, { limits: null },
  { limits: { typo: 1 } }, { limits: { typo: undefined } }, { palette: 'bogus' }, { useClassColors: 1 }]) {
  assert.equal(render(sample, options).error.code, 'invalid_argument');
}
for (const options of [
  { columns: undefined },
  { rows: undefined },
  { limits: undefined },
  { limits: { max_cells: undefined } },
  { palette: undefined, useClassColors: undefined },
]) {
  assert.deepEqual(render(sample, options), frame);
}
assert.equal(render(sample, { columns: 0 }).error.columns, 0);
assert.equal(render(sample, { rows: 0 }).error.rows, 0);
assert.equal(parse(sample, { columns: 10 }).error.code, 'invalid_argument');
assert.equal(parse(sample, { columns: undefined }).error.code, 'invalid_argument');
const receiver = parse(sample);
assert.equal(receiver.layout.call({}, {}).error.code, 'invalid_argument');
const closed = receiver.layout({ get columns() { receiver.close(); return 80; } });
assert.equal(closed.error.code, 'invalid_argument');
const broken = 'flowchart LR\nA -->';
const syntax = parse(broken).error;
assert.deepEqual(syntax.range, { start: 18, end: 18 });
assert.equal(syntax.expected, 'endpoint');
assert.deepEqual(JSON.parse(run(broken, '--json').stdout).error, syntax);
const short = run(sample, '--rows=1', '--json');
assert.equal(short.status, 2);
assert.deepEqual(JSON.parse(short.stdout).error, render(sample, { rows: 1 }).error);
assert.deepEqual(JSON.parse(run(sample, '--rows', String(frame.height), '--json').stdout).frame, frame);
const steps = read('flow-edge-steps.mmd');
const warning = run(steps);
assert.equal(warning.status, 0);
assert.equal(warning.stdout, render(steps).lines.map(l => l.text).join('\n') + '\n');
assert.equal(warning.stderr, 'line 3: animation steps shown as static edge labels\n');

const request = read('request.mmd');
for (const cols of [1, 26, 27, 120]) snapshot(request, cols, cols);
assert.deepEqual(covered, new Set(readdirSync(fixtures).filter(name => /^cli-.*\.json$/.test(name))));

const plain = run(request, '--columns', '26');
assert.equal(plain.status, 0);
assert.equal(plain.stdout, JSON.parse(read('cli-26.json')).lines.join('\n') + '\n');

const eqFlag = run(request, '--columns=26');
assert.equal(eqFlag.status, 0);
assert.equal(eqFlag.stdout, plain.stdout);

const fromFile = run('', '--columns=26', fileURLToPath(new URL('request.mmd', fixtures)));
assert.equal(fromFile.status, 0);
assert.equal(fromFile.stdout, plain.stdout);

const explicitStdin = run(request, '--columns=26', '-');
assert.equal(explicitStdin.status, 0);
assert.equal(explicitStdin.stdout, plain.stdout);

const stripAnsi = s => s.replace(/\x1b\[[0-9;]*m/g, '');
for (const flags of [['--ansi'], ['--ansi=truecolor'], ['--color', 'always'], ['--color=truecolor']]) {
  const colored = run(request, '--columns=26', ...flags);
  assert.equal(colored.status, 0, flags.join(' '));
  assert.equal(colored.stderr, '', flags.join(' '));
  assert.ok(colored.stdout.includes('\x1b['), flags.join(' '));
  if (flags.includes('--ansi=truecolor') || flags.includes('--color=truecolor')) {
    assert.ok(colored.stdout.includes('\x1b[38;2;'), flags.join(' '));
  }
  assert.equal(stripAnsi(colored.stdout), plain.stdout, flags.join(' '));
}
for (const flags of [['--color=never'], ['--color=auto']]) {
  const uncolored = run(request, '--columns=26', ...flags);
  assert.equal(uncolored.status, 0, flags.join(' '));
  assert.equal(uncolored.stdout, plain.stdout, flags.join(' '));
}

const zonVersion = readFileSync(new URL('../build.zig.zon', import.meta.url), 'utf8').match(/\.version\s*=\s*"([^"]+)"/)?.[1];
assert.ok(zonVersion);
for (const flag of ['--version', '-V']) {
  const ver = run('', flag);
  assert.equal(ver.status, 0, flag);
  assert.equal(ver.stderr, '', flag);
  assert.equal(ver.stdout, `meruni ${zonVersion}\n`, flag);
}
for (const flag of ['--help', '-h']) {
  const help = run('', flag);
  assert.equal(help.status, 0, flag);
  assert.equal(help.stderr, '', flag);
  assert.ok(help.stdout.includes('Usage: meruni'), flag);
}

// Invalid arguments exit before reading stdin. Writing a diagram here can race exit and cause EPIPE.
for (const args of [
  ['--columns'], ['--columns', '-1'], ['--columns=-1'], ['--max-input-bytes'],
  ['--max-input-bytes=-1'], ['--max-cells', 'bad'], ['--color'], ['--color=bad'],
  ['--json', '--ansi'], ['--json', '--ansi=truecolor'], ['--json', '--color=always'], ['--unknown'], ['a.mmd', 'b.mmd'],
]) {
  const bad = run(undefined, ...args);
  assert.equal(bad.status, 2);
  assert.equal(bad.stdout, '');
  assert.match(bad.stderr, /^meruni: /, args.join(' '));
}

const tooNarrow = run(request, '--columns', '25');
assert.equal(tooNarrow.status, 2);
assert.equal(tooNarrow.stdout, '');
assert.match(tooNarrow.stderr, /^no_fit: /);

const largeCli = run('flowchart LR\nA --> B\n%% ' + 'x'.repeat(4200), '--max-input-bytes', '5000', '--json');
assert.equal(largeCli.status, 0);
assert.equal(JSON.parse(largeCli.stdout).frame.width, 17);
const hugeBudgetCli = run('flowchart LR\nA --> B\n', '--max-input-bytes', '18446744073709551615', '--json');
assert.equal(hugeBudgetCli.status, 0);
assert.equal(JSON.parse(hugeBudgetCli.stdout).frame.width, 17);
const tinyCells = run(request, '--max-cells=4', '--json');
assert.equal(tinyCells.status, 2);
assert.equal(JSON.parse(tinyCells.stdout).error.code, 'limit_exceeded');
const missingFile = run('', 'fixtures/does-not-exist.mmd');
assert.equal(missingFile.status, 2);
assert.equal(missingFile.stdout, '');
assert.ok(missingFile.stderr.includes('fixtures/does-not-exist.mmd'));
assert.equal(render(request, []).error?.code, 'invalid_argument');
for (const [input, code] of [[Buffer.of(0xff), 'invalid_utf8'], ['A'.repeat(4097), 'limit_exceeded']]) {
  const bad = run(input, '--json');
  assert.equal(bad.status, 2);
  assert.equal(JSON.parse(bad.stdout).error.code, code);
}
console.log(`CLI: ${covered.size} snapshots, plain output, errors and exact-width boundaries passed.`);

// Some reference layouts omit a field or collapse rails. Check retained
// semantics instead of adopting those omissions as the expected rendering.
const references = readdirSync(fixtures).filter(file => file.endsWith('.lovely-0.3.3.json'));
for (const file of references) {
  const name = file.split('.')[0];
  const ref = JSON.parse(read(file));
  const input = read(name + '.mmd');
  const result = observe(render(input), input);
  assert.deepEqual(ref.warnings, [], file);
  if (name === 'class-syntax-inline-body') {
    assert.ok(!ref.lines.join('\n').includes('+name: String'));
    assert.ok(result.lines.join('\n').includes('+name: String'));
  } else if (name === 'class-complex-topology' || name === 'class-bidirectional') {
    const labels = name === 'class-bidirectional' ? ['inherits', 'calls'] : ['writes', 'audits', 'clones'];
    for (const word of labels) {
      assert.ok(ref.lines.join('\n').includes(word), word);
      assert.ok(result.lines.join('\n').includes(word), word);
    }
  } else if (name === 'class-namespace') {
    assert.ok(!ref.lines.join('').includes('Example'));
    assert.equal(result.lines.filter(line => line.includes('Example')).length, 2);
    assert.equal(result.lines.filter(line => line.includes('▼')).length, 1);
  } else if (name === 'sequence-activation') {
    assert.ok(result.lines.some(line => line.includes('║(─╯')));
    assert.ok(result.lines.some(line => line.includes('─>│')));
    assert.deepEqual(result.lines.map(s => s.replace('║(─╯', '║◄─╯').replace('─>│', '─▶│')), ref.lines);
  } else {
    assert.deepEqual(result, ref, name);
  }
}
console.log(`Reference: ${references.length} pinned layouts and semantic checks passed.`);

// The offline audit protects accept/reject decisions even without the npm package.
const rows = read('parity/syntax-audit.tsv').trimEnd().split('\n').slice(1);
for (const row of rows) {
  const [id, , status, , , width, , source] = row.split('\t');
  const result = render(source.replaceAll('\\n', '\n').replaceAll('\\t', '\t') + '\n', { columns: 180 });
  assert.equal(result.error ? 'error' : 'art', status, id);
  if (status === 'art') assert.equal(result.width, Number(width), id);
}
console.log(`Syntax audit: ${rows.length} statuses and widths passed.`);
