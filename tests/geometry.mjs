// Topology tests trace glyphs independently. Here we verify that the public
// paths, hits and source identities describe that same picture after reflow.
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';

const { parse, render } = createRequire(import.meta.url)('../zig-out/lib/meruni_native.node');
const base = new URL('../fixtures/', import.meta.url);
let paths = 0;

function checkPath(layout, elements, entry, frame, context) {
  const { id, relation } = entry;
  const { visibility, regions, segments } = layout.element(id);
  if (visibility !== 'visible') {
    assert.deepEqual(regions, [], context);
    assert.deepEqual(segments, [], context);
    if (visibility === 'collapsed') {
      assert.equal(layout.element(entry.representative).visibility, 'visible', context);
    }
    return;
  }
  assert.ok(segments.length, context);
  const owned = new Set();
  for (const { role, rect: r } of regions) {
    // A legend contains another arrow, but it does not connect the nodes.
    if (!['edge', 'border'].includes(role) || /^\d+\. /.test(frame.lines[r.y].text)) continue;
    for (let x = r.x; x < r.x + r.width; x++) owned.add(x + r.y * frame.width);
  }
  let prev;
  for (const { from, to } of segments) {
    if (prev) assert.deepEqual(prev, from, context);
    const dx = Math.sign(to.x - from.x), dy = Math.sign(to.y - from.y);
    assert.ok(!dx || !dy, context);
    for (let { x, y } = from; ; x += dx, y += dy) {
      assert.ok(layout.hitTest(x, y).ids.includes(id), context);
      owned.delete(x + y * frame.width);
      if (x === to.x && y === to.y) break;
    }
    prev = to;
  }
  assert.equal(owned.size, 0, context);
  const tips = [segments[0].from, segments.at(-1).to];
  for (const [i, { x, y }] of tips.entries()) {
    const node = relation.ends[i], visible = elements[node].representative ?? node;
    const nearby = [[x - 1, y], [x + 1, y], [x, y - 1], [x, y + 1]];
    assert.ok(nearby.some(([a, b]) => a >= 0 && b >= 0 && layout.hitTest(a, b).ids.includes(visible)), context);
  }
  paths++;
}

function check(source, name, views) {
  const doc = parse(source);
  assert.ok(!doc.error, name);
  try {
    const elements = doc.elements();
    for (const columns of views) {
      const layout = doc.layout(columns ? { columns } : {});
      if (layout.error) {
        assert.ok(columns && layout.error.code === 'no_fit', name);
        continue;
      }
      try {
        const frame = layout.render();
        assert.deepEqual(layout.size(), { width: frame.width, height: frame.height }, name);
        if (!columns) {
          const { width, height } = frame;
          assert.deepEqual(doc.render({ columns: width, rows: height }), frame, name);
          for (const view of [{ columns: width, rows: height - 1 }, { columns: width - 1, rows: height }]) {
            const fit = doc.render(view);
            if (fit.error) assert.equal(fit.error.code, 'no_fit', name);
            else assert.ok(fit.width <= view.columns && fit.height <= view.rows, name);
          }
        }
        for (const entry of elements) {
          if (entry.relation) checkPath(layout, elements, entry, frame, name + '@' + columns + '/' + entry.id);
        }
      } finally {
        layout.close();
      }
    }
  } finally {
    doc.close();
  }
}

for (const folder of ['', 'eval/']) {
  for (const name of readdirSync(new URL(folder, base)).filter(name => name.endsWith('.mmd'))) {
    const source = readFileSync(new URL(folder + name, base), 'utf8');
    check(source, name, [null, 40, 72, 80, 120]);
  }
}

for (const source of [
  'flowchart LR; A --> B --> C --> D; C --> A; D --> A',
  'flowchart LR; A --> B; A --> B',
  'flowchart LR; A -->|label too long for an inline caption| B',
  'stateDiagram-v2; state G {; state X; state A; A --> X; }; state H {; state X; state B; B --> X; }; A --> B',
]) check(source, source, [null]);

// Both ends touch the same box: only the final drawing distinguishes source
// from destination. The first path cell follows declaration order, not rank.
for (const dir of ['LR', 'RL', 'TD', 'BT']) {
  for (const op of ['-->', '<--']) {
    const doc = parse('flowchart ' + dir + '; A ' + op + ' A');
    const layout = doc.layout();
    const edge = doc.elements().find(e => e.relation);
    doc.close();
    const path = layout.element(edge.id).segments;
    const { x, y } = op === '-->' ? path.at(-1).to : path[0].from;
    assert.match([...layout.render().lines[y].text][x], /[▲▼◄▶]/, dir + op);
    layout.close();
  }
}

// Click the printed name, not a coordinate obtained from the geometry
// being tested. These ASCII examples use different identity rules.
for (const [source, token, label, kind] of [
  ['classDiagram; namespace P { namespace Q { class Child } }', 'P {', 'P / Q', 'group'],
  ['gitGraph; commit; branch work; commit; checkout main; merge work', 'work', 'work', 'branch'],
  ['xychart; x-axis [Jan,Feb]; line [1,2]', 'Jan', 'Jan', 'axis'],
]) {
  const doc = parse(source);
  const entry = doc.elementsAt(source.indexOf(token)).find(e => e.kind === kind);
  assert.ok(entry, source);
  const layout = doc.layout();
  doc.close();
  const lines = layout.render().lines;
  const y = lines.findIndex(line => line.text.includes(label));
  assert.ok(y >= 0, source);
  const x = lines[y].text.indexOf(label);
  assert.ok(layout.hitTest(x, y).ids.includes(entry.id), source);
  layout.close();
}

const hiddenDoc = parse('flowchart TD; A ~~~ B');
const hiddenLayout = hiddenDoc.layout();
const invisible = hiddenDoc.elements().find(e => e.relation);
assert.equal(hiddenLayout.element(invisible.id).visibility, 'hidden');
assert.deepEqual(hiddenLayout.element(invisible.id).segments, []);
hiddenLayout.close();
hiddenDoc.close();

// Negative controls: comparing labels or the set of links/cards alone would
// accept both of these swaps. Read the actual spans in screen order.
const twins = render('flowchart LR; A[同名] --> B[同名]; click A "/left"; click B "/right"');
const links = frame => frame.lines.flatMap(line => line.spans.filter(s => s[2] === 'text').map(s => frame.styles[s[3]].href));
assert.deepEqual(links(twins), ['/left', '/right']);
twins.styles.reverse();
assert.notDeepEqual(links(twins), ['/left', '/right']);
for (const dir of ['LR', 'RL']) {
  const frame = render('classDiagram; direction ' + dir + '; A "1" --> "n" B : has');
  const expected = dir === 'LR' ? ['1', 'has', 'n'] : ['n', 'has', '1'];
  const labels = row => row.spans.filter(s => s[2] === 'edgeLabel')
    .map(([start, end]) => Buffer.from(row.text).toString('utf8', start, end));
  const row = frame.lines.find(line => line.text.includes('has'));
  assert.deepEqual(labels(row), expected);
  const swapped = row.text.replace(/[1n]/g, ch => ch === '1' ? 'n' : '1');
  assert.notDeepEqual(labels({ ...row, text: swapped }), expected);
}
console.log('Geometry: ' + paths + ' visible paths, endpoints, visibility and exact viewports passed.');
