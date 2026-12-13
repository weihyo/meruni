import {referenceSpanMetadata} from './metadata-diff.mjs';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const dir = process.argv[2];
if (!dir) throw new Error('Pass the path to node_modules/lovely-mermaid');
const manifest = JSON.parse(readFileSync(resolve(dir, 'package.json'), 'utf8'));
assert.equal(manifest.name, 'lovely-mermaid');
assert.equal(manifest.version, '0.3.3');
const { render, diagramKind } = await import(pathToFileURL(resolve(dir, manifest.exports['.'].default)));
const fixtures = new URL('../fixtures/', import.meta.url);
const read = (name) => readFileSync(new URL(name, fixtures), 'utf8');

// These changes preserve information lost by the reference, or distinguish
// a through crossing from a junction. Keep the reference side explicit too.
const differences = new Map([
  ['er', ['string name │', 'string name "customer name"', 'places']],
  ['er-encoded-attributes', ['string email PK,UK │', 'string email PK,UK "mail"', 'uses & serves']],
  ['class-namespace', ['│ A │', '│ Example │', '▼']],
  ['class-cardinalities', ['┌──────┐\n  │ Book', '┌───┴──┐\n  │ Book', '查找']],
  ['class-cardinalities-rl', ['nholds', '0..1  holds   n', 'implements']],
  ['gitgraph', ['├─┼─┐', '├─╪─┐', 'merge-feature']],
  ['gitgraph-labels', ['● new 中', '◉ new 中', '发布 分支']],
  ['mindmap-labels', ['中文中文…', '字moretext', 'Build snake_case']],
  ['pie-label-cleanup', ['abcdefghijklmnopqrstuvw…', 'abcdefghijklmnopqrstuvwxy', '67%']],
  ['sequence-activation', ['║◄─╯', '║(─╯', 'check']],
]);

const manifestKinds = read('diagrams.txt').trim().split(/\r?\n/);
const testedKinds = new Set();
for (const [input, snapshot, expectedKind] of [
  ['request', '27'], ['request', '120'],
  ...manifestKinds.map(input => [input, input]),
  ['frontmatter', 'frontmatter', 'mindmap'],
  ["flow-subgraph-nested", "flow-subgraph-nested", "flowchart"],
  ...["flow-v2-shapes", "flow-v2-links"].map(input => [input, input, "flowchart"]),
  ['pie-fractions', 'pie-fractions', 'pie'],
  ['pie-label-cleanup', 'pie-label-cleanup', 'pie'],
  ['git-inline', 'git-inline', 'gitgraph'],
  ['timeline-inline', 'timeline-inline', 'timeline'],
  ...['class-cardinalities', 'class-cardinalities-rl'].map(input => [input, input, 'class']),
  ['class-metadata', 'class-metadata', 'class'],
  ['class-metadata-duplicate', 'class-metadata-duplicate', 'class'],
  ['class-namespace', 'class-namespace', 'class'],
  ...["class-syntax-annotation", "class-syntax-label", "class-syntax-generics"].map(input => [input, input, "class"]),
  ...['state-parallel', 'state-parallel-lr'].map(input => [input, input, 'state']),
  ['gitgraph-labels', 'gitgraph-labels', 'gitgraph'],
  ['mindmap-labels', 'mindmap-labels', 'mindmap'],
  ...['state-metadata', 'state-metadata-nested'].map(input => [input, input, 'state']),
  ['state-descriptions', 'state-descriptions', 'state'],
  ['er-encoded-attributes', 'er-encoded-attributes', 'er'],
  ['state-composite', 'state-composite', 'state'],
  ['state-reverse', 'state-reverse', 'state'],
  ...['sequence-control', 'sequence-activation', 'sequence-note-only'].map(input => [input, input, 'sequence']),
]) {
  const source = read(`${input}.mmd`);
  const kind = diagramKind(source);
  assert.equal(kind, expectedKind ?? (input === 'branch' || input === 'request' ? 'flowchart' : input));
  testedKinds.add(kind);
  const reference = render(source);
  const demo = JSON.parse(read(`cli-${snapshot}.json`));
  assert.ok(reference, input);
  assert.deepEqual(demo.warnings, reference.warnings, input);
  assert.deepEqual(demo.classDefs ?? {}, reference.classDefs, input);
  const metadata = referenceSpanMetadata(reference.styled);
  if (input === 'state-metadata-nested') {
    assert.deepEqual(demo.lines, reference.plain, input);
    const select = (rows, meta) => meta.map(m => [rows[m.row][m.span][0], m.classes, m.href]);
    const oldRows = reference.styled.map(row => row.map(span => [span.text, span.role]));
    const actual = select(demo.spans, demo.spanMetadata);
    assert.deepEqual(actual.filter(([, classes]) => !classes.includes('outer')), select(oldRows, metadata));
    assert.ok(actual.some(([text, classes]) => text.trim() === 'Work' && classes.includes('outer')));
    console.log(input + ': same geometry, additional parent frame metadata');
    continue;
  }
  assert.deepEqual(demo.spanMetadata ?? [], metadata, input);
  if (differences.has(input)) {
    const [original, retained, shared] = differences.get(input);
    const before = reference.plain.join('\n'), after = demo.lines.join('\n');
    assert.ok(before.includes(original) && !before.includes(retained), input);
    assert.ok(after.includes(retained) && !after.includes(original), input);
    assert.ok(before.includes(shared) && after.includes(shared), input);
    differences.delete(input);
    console.log(input + ': intentional difference, checked ' + retained);
    continue;
  }
  assert.equal(demo.width, reference.width, input);
  assert.deepEqual(demo.lines, reference.plain, input);
  assert.deepEqual(demo.spans, reference.styled.map(row => row.map(span => [span.text, span.role])), input);
  console.log(`${input}/${snapshot}: exact width, lines, spans and warnings`);
}
assert.equal(differences.size, 0);
assert.deepEqual([...testedKinds].sort(), [
  'class', 'er', 'flowchart', 'gitgraph', 'mindmap', 'pie', 'sequence', 'state', 'timeline',
]);
