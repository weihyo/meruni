// Offline comparison only. The pinned Mermaid observations use text/role
// pairs; native spans reference byte offsets, not JavaScript code units.
import assert from 'node:assert/strict';

export function observe(frame, source) {
  if (frame.error) return frame;
  assert.equal(frame.height, frame.lines.length);
  const spanMetadata = [];
  const spans = frame.lines.map(({ text, spans }, row) => {
    const bytes = Buffer.from(text);
    let cursor = 0;
    const pieces = spans.map(([start, end, role, style], span) => {
      assert.equal(start, cursor);
      assert.ok(start < end && end <= bytes.length);
      cursor = end;
      if (style !== undefined) {
        assert.ok(frame.styles[style]);
        spanMetadata.push({ row, span, ...frame.styles[style] });
      }
      const part = bytes.toString('utf8', start, end);
      assert.equal(Buffer.byteLength(part), end - start);
      return [part, role];
    });
    assert.equal(cursor, bytes.length);
    assert.equal(pieces.map(([s]) => s).join(''), text);
    return pieces;
  });
  const warnings = frame.diagnostics.map(({ range, message }) => {
    if (!range) return message;
    const line = Buffer.from(source).toString('utf8', 0, range.start).split('\n').length;
    return 'line ' + line + ': ' + message;
  });
  const result = { width: frame.width, lines: frame.lines.map(line => line.text), spans, warnings };
  if (frame.definitions.length) {
    result.classDefs = Object.fromEntries(frame.definitions.map(({ name, properties }) => [name, Object.fromEntries(properties)]));
  }
  if (spanMetadata.length) result.spanMetadata = spanMetadata;
  return result;
}
