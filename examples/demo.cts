import type { MeruniNative, Outcome } from './meruni-native.cjs';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const modulePath = fs.existsSync(__dirname + '/../lib/meruni_native.node')
  ? '../lib/meruni_native.node' : '../zig-out/lib/meruni_native.node';
const { parse, render } = require(modulePath) as MeruniNative;
const source: string = fs.readFileSync('fixtures/request.mmd', 'utf8');

function ok<T extends object>(value: Outcome<T>): T {
  if ('error' in value) throw new Error(value.error.message);
  return value;
}

const diagram = ok(parse(source));
try {
  for (const columns of [27, 26, 120]) {
    const layout = ok(diagram.layout({ columns, rows: 3 }));
    try {
      const { width, height } = ok(layout.size());
      const frame = ok(layout.render({ palette: 'truecolor' }));
      assert.equal(width, Math.min(27, columns));
      assert.equal(height, frame.lines.length);
      const plain = frame.lines.map(line => line.text).join('\n');
      assert.equal(frame.ansi?.replace(/\x1b\[[0-9;]*m/g, ''), plain);
      if (columns !== 120) console.log('Node-API / TypeScript: ' + columns + ' columns\n' + plain);

      const edge = ok(diagram.elementsAt(Buffer.byteLength(source.split('-->')[0])))[0];
      const placement = layout.element(edge.id);
      if (!placement || 'error' in placement) throw new Error('missing edge');
      const { x, y } = placement.regions[0].rect;
      assert.ok(ok(layout.hitTest(x, y)).ids.includes(edge.id));
    } finally {
      layout.close();
    }
  }
  const small = diagram.layout({ rows: 1 });
  assert.ok('error' in small && small.error.code === 'no_fit' && small.error.rows === 1);
} finally {
  diagram.close();
}

const names = ['diagrams', 'syntax'].flatMap(list =>
  String(fs.readFileSync('fixtures/' + list + '.txt', 'utf8')).trim().split(/\s+/));
for (const name of names) {
  const input: string = fs.readFileSync('fixtures/' + name + '.mmd', 'utf8');
  const doc = ok(parse(input));
  try {
    for (const columns of [120, 40, 1, 80, 120]) {
      const frame = doc.render({ columns });
      assert.deepEqual(frame, render(input, { columns }), name);
      if ('error' in frame) continue;
      for (const line of frame.lines) {
        const bytes = Buffer.from(line.text);
        const pieces = line.spans.map(([start, end]) => bytes.toString('utf8', start, end));
        assert.equal(pieces.join(''), line.text);
      }
    }
  } finally {
    doc.close();
  }
}
console.log('Node-API / TypeScript: repeated layout and UTF-8 span checks passed');
