// Complex diagram evaluation suite: compare current Meruni against persisted
// lovely-mermaid@0.3.3 baselines (or refresh baselines from a local package).
//
// Usage:
//   node scripts/eval-complex.mjs [--check] [--write-docs] [--refresh-ref <pkg-dir>]
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const ROOT = new URL('../', import.meta.url);
const EVAL_DIR = new URL('../fixtures/eval/', import.meta.url);
const DOCS_DIR = new URL('../docs/', import.meta.url);

const require = createRequire(import.meta.url);
import { observe } from './observations.mjs';
const { render: renderMeruni } = require('../zig-out/lib/meruni_native.node');

const args = process.argv.slice(2);
let checkMode = false;
let writeDocs = false;
let refreshRefDir = null;
for (let i = 0; i < args.length; i++) {
  if (args[i] === '--check') checkMode = true;
  else if (args[i] === '--write-docs') writeDocs = true;
  else if (args[i] === '--refresh-ref') {
    refreshRefDir = args[++i];
    if (!refreshRefDir) throw new Error('--refresh-ref requires a path to lovely-mermaid@0.3.3');
  } else {
    throw new Error(`Unknown argument: ${args[i]}`);
  }
}

const manifest = JSON.parse(readFileSync(new URL('manifest.json', EVAL_DIR), 'utf8'));
const segmenter = new Intl.Segmenter('en', { granularity: 'grapheme' });

function isWideCodePoint(cp) {
  return (
    (cp >= 0x1100 && cp <= 0x115f) ||
    cp === 0x2329 || cp === 0x232a ||
    (cp >= 0x2e80 && cp <= 0x303e) ||
    (cp >= 0x3041 && cp <= 0x33ff) ||
    (cp >= 0x3400 && cp <= 0x4dbf) ||
    (cp >= 0x4e00 && cp <= 0xa4cf) ||
    (cp >= 0xa960 && cp <= 0xa97f) ||
    (cp >= 0xac00 && cp <= 0xd7a3) ||
    (cp >= 0xf900 && cp <= 0xfaff) ||
    (cp >= 0xfe10 && cp <= 0xfe19) ||
    (cp >= 0xfe30 && cp <= 0xfe6f) ||
    (cp >= 0xff01 && cp <= 0xff60) ||
    (cp >= 0xffe0 && cp <= 0xffe6) ||
    (cp >= 0x1f300 && cp <= 0x1faff) ||
    (cp >= 0x20000 && cp <= 0x3fffd)
  );
}

function clusterCells(cluster) {
  let wide = false;
  let regional = 0;
  let hasVisible = false;
  for (const ch of cluster) {
    const cp = ch.codePointAt(0);
    if (cp >= 0x1f1e6 && cp <= 0x1f1ff) regional++;
    if (cp === 0xfe0f || cp === 0x200d) wide = true;
    if (isWideCodePoint(cp)) wide = true;
    if (!/\p{Mn}|\p{Me}|\p{Cf}|\p{Cc}/u.test(ch)) hasVisible = true;
  }
  if (regional >= 2) return 2;
  if (!hasVisible) return 0;
  return wide ? 2 : 1;
}

function lineVisualWidth(line) {
  let cols = 0;
  for (const { segment } of segmenter.segment(line)) cols += clusterCells(segment);
  return cols;
}

function contentChars(spans) {
  return spans
    .flat()
    .filter(([, role]) => role === 'text' || role === 'edgeLabel' || role === 'title')
    .flatMap(([text]) => [...text.replaceAll(/\s/gu, '')])
    .sort();
}

function analyzeArt(lines, spans, width, mustContain, wordMode = false) {
  let crossings = 0;
  let bends = 0;
  let legends = 0;
  let maxVisualWidth = 0;
  for (let i = 0; i < lines.length; i++) {
    maxVisualWidth = Math.max(maxVisualWidth, lineVisualWidth(lines[i]));
    const row = spans[i] ?? [];
    for (const [text, role] of row) {
      if (role !== 'edge') continue;
      crossings += text.match(/[╪╫]/gu)?.length ?? 0;
      bends += text.match(/[┌┐└┘┏┓┗┛╮╯]/gu)?.length ?? 0;
    }
    if (/^\d+\. .+ (?:→|>|↔|[o×◄]?─[o×▶]?) .+: /.test(lines[i]) && row.some(([, role]) => role === 'edgeLabel')) {
      legends++;
    }
  }
  const flat = lines.join('\n');
  const folded = flat.replace(/[│║┌┐└┘╭╮╰╯╔╗╚╝├┤┬┴┼╪╫─━╌╎]/gu, ' ').replace(/\s+/g, ' ');
  const tokens = wordMode
    ? [...new Set(mustContain.flatMap(t => t.split(/\s+/u).filter(Boolean)))]
    : mustContain;
  const missing = tokens.filter(token => !flat.includes(token) && !folded.includes(token));
  return {
    width,
    rows: lines.length,
    cells: width * lines.length,
    crossings,
    bends,
    legends,
    maxVisualWidth,
    missing,
  };
}

function timeMedianMs(fn) {
  // Warm up twice, then collect 9 median samples (min 4ms per sample).
  fn();
  fn();
  const samples = [];
  for (let i = 0; i < 9; i++) {
    const start = performance.now();
    let runs = 0;
    let elapsed = 0;
    while (elapsed < 4) {
      fn();
      runs++;
      elapsed = performance.now() - start;
    }
    samples.push(elapsed / runs);
  }
  samples.sort((a, b) => a - b);
  return +samples[4].toFixed(4);
}

const refPath = new URL('lovely-0.3.3.json', EVAL_DIR);
let refStore;

if (refreshRefDir) {
  const abs = resolve(refreshRefDir);
  const pkg = JSON.parse(readFileSync(resolve(abs, 'package.json'), 'utf8'));
  assert.equal(pkg.name, 'lovely-mermaid', 'expected lovely-mermaid package');
  assert.equal(pkg.version, '0.3.3', 'expected lovely-mermaid@0.3.3');
  const { render: renderRef } = await import(pathToFileURL(resolve(abs, pkg.exports['.'].default)));
  const entries = {};
  for (const item of manifest) {
    const source = readFileSync(new URL(`${item.id}.mmd`, EVAL_DIR), 'utf8');
    let raw;
    let thrown = null;
    try {
      raw = renderRef(source);
    } catch (e) {
      thrown = String(e);
    }
    if (thrown) {
      entries[item.id] = { status: 'throws', error: thrown };
    } else if (!raw) {
      entries[item.id] = { status: 'null' };
    } else {
      const spans = raw.styled.map(row => row.map(s => [s.text, s.role]));
      const medianMs = timeMedianMs(() => renderRef(source));
      entries[item.id] = {
        status: 'art',
        width: raw.width,
        lines: raw.plain,
        spans,
        warnings: raw.warnings ?? [],
        classDefs: raw.classDefs ?? {},
        medianMs,
      };
    }
  }
  refStore = {
    referencePackage: `${pkg.name}@${pkg.version}`,
    cases: entries,
  };
  writeFileSync(refPath, JSON.stringify(refStore, null, 2) + '\n', 'utf8');
  console.log(`Refreshed ${Object.keys(entries).length} reference baselines in fixtures/eval/lovely-0.3.3.json`);
} else {
  refStore = JSON.parse(readFileSync(refPath, 'utf8'));
}

const rows = [];
for (const item of manifest) {
  const source = readFileSync(new URL(`${item.id}.mmd`, EVAL_DIR), 'utf8');
  const ref = refStore.cases[item.id];
  assert.ok(ref, `missing lovely-mermaid baseline for ${item.id} (run --refresh-ref)`);

  const cur = observe(renderMeruni(source), source);
  const narrow = observe(renderMeruni(source, { columns: item.narrowCols }), source);
  const curMedianMs = checkMode ? null : timeMedianMs(() => renderMeruni(source));

  if (checkMode) {
    assert.ok(!cur.error, `${item.id}: natural render failed: ${JSON.stringify(cur.error)}`);
    assert.equal(cur.lines.length, cur.spans.length, `${item.id}: lines/spans length mismatch`);
    for (let y = 0; y < cur.spans.length; y++) {
      assert.equal(cur.spans[y].map(([t]) => t).join(''), cur.lines[y], `${item.id}: span concat row ${y}`);
    }
    for (const m of cur.spanMetadata ?? []) {
      assert.ok(cur.spans[m.row]?.[m.span], `${item.id}: invalid spanMetadata (${m.row}, ${m.span})`);
    }
    const stats = analyzeArt(cur.lines, cur.spans, cur.width, item.mustContain);
    assert.ok(stats.maxVisualWidth <= cur.width, `${item.id}: visual width ${stats.maxVisualWidth} > ${cur.width}`);
    assert.deepEqual(stats.missing, [], `${item.id}: missing expected labels in Meruni output`);

    assert.ok(!narrow.error, `${item.id}: narrow(${item.narrowCols}) failed: ${JSON.stringify(narrow.error)}`);
    assert.ok(narrow.width <= item.narrowCols, `${item.id}: narrow width ${narrow.width} > ${item.narrowCols}`);
    const narrowStats = analyzeArt(narrow.lines, narrow.spans, narrow.width, item.mustContain, true);
    assert.ok(narrowStats.maxVisualWidth <= narrow.width, `${item.id}: narrow visual width ${narrowStats.maxVisualWidth} > ${narrow.width}`);
    assert.deepEqual(narrowStats.missing, [], `${item.id}: missing expected words in narrow(${item.narrowCols}) output`);
    assert.deepEqual(contentChars(narrow.spans), contentChars(cur.spans), `${item.id}: narrow(${item.narrowCols}) changed visible characters`);
  }

  const refStats = ref.status === 'art'
    ? analyzeArt(ref.lines, ref.spans, ref.width, item.mustContain)
    : { width: 0, rows: 0, cells: 0, crossings: 0, bends: 0, legends: 0, maxVisualWidth: 0, missing: item.mustContain };
  const curStats = !cur.error
    ? analyzeArt(cur.lines, cur.spans, cur.width, item.mustContain)
    : { width: 0, rows: 0, cells: 0, crossings: 0, bends: 0, legends: 0, maxVisualWidth: 0, missing: item.mustContain };
  const narrowStats = !narrow.error
    ? analyzeArt(narrow.lines, narrow.spans, narrow.width, item.mustContain, true)
    : null;

  rows.push({
    item,
    source,
    ref,
    refStats,
    cur,
    curStats,
    narrow,
    narrowStats,
    curMedianMs,
  });
}

if (checkMode) {
  const refDroppedCases = rows.filter(r => r.refStats.missing.length > 0).length;
  const refWarnTotal = rows.reduce((s, r) => s + (r.ref.warnings?.length ?? 0), 0);
  console.log(
    `Complex eval: ${rows.length}/${rows.length} passed all invariants ` +
    `(0 missing labels, 0 width violations; lovely-mermaid@0.3.3 drops elements in ${refDroppedCases}/${rows.length} cases with ${refWarnTotal} warnings).`,
  );
} else {
  const header = [
    'id'.padEnd(29),
    'kind'.padEnd(10),
    'lovely (WxH, warn, miss)'.padEnd(26),
    'meruni (WxH, warn, miss)'.padEnd(26),
    'narrow'.padEnd(11),
    'speed (ms)',
  ].join(' | ');
  console.log(header);
  console.log('-'.repeat(header.length));
  for (const r of rows) {
    const refCell = r.ref.status === 'art'
      ? `${r.refStats.width}x${r.refStats.rows} w=${r.ref.warnings.length} m=${r.refStats.missing.length}`
      : r.ref.status;
    const curCell = r.cur.error
      ? `ERR:${r.cur.error.code}`
      : `${r.curStats.width}x${r.curStats.rows} w=${r.cur.warnings.length} m=${r.curStats.missing.length}`;
    const narrowCell = r.narrow.error
      ? `${r.item.narrowCols}:ERR`
      : `${r.item.narrowCols}->${r.narrow.width}`;
    const speedCell = r.ref.medianMs != null && r.curMedianMs != null
      ? `${r.ref.medianMs.toFixed(2)} vs ${r.curMedianMs.toFixed(2)} (${(r.ref.medianMs / r.curMedianMs).toFixed(1)}x)`
      : `${r.curMedianMs?.toFixed(2) ?? '-'}`;
    console.log([
      r.item.id.padEnd(29),
      r.item.kind.padEnd(10),
      refCell.padEnd(26),
      curCell.padEnd(26),
      narrowCell.padEnd(11),
      speedCell,
    ].join(' | '));
  }
}

if (writeDocs) {
  function escHtml(s) {
    return s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
  }

  function formatSpanHtml(text) {
    if (/^[\x20-\x7e]*$/.test(text)) return escHtml(text);
    const out = [];
    let buf = '';
    for (const { segment } of segmenter.segment(text)) {
      if (clusterCells(segment) === 2) {
        if (buf) {
          out.push(escHtml(buf));
          buf = '';
        }
        out.push(`<i class="w">${escHtml(segment)}</i>`);
      } else {
        buf += segment;
      }
    }
    if (buf) out.push(escHtml(buf));
    return out.join('');
  }

  const ROLE_CLS = { border: 'b', edge: 'e', edgeLabel: 'l', text: 't', title: 'h' };

  function renderSpansHtml(spans) {
    return spans
      .map(row => '<span class="ln">' + row.map(([text, role]) => {
        const inner = formatSpanHtml(text);
        const cls = ROLE_CLS[role];
        return cls ? `<span class="${cls}">${inner}</span>` : inner;
      }).join('') + '</span>')
      .join('');
  }

  const totalCases = rows.length;
  const kinds = [...new Set(rows.map(r => r.item.kind))];
  const curZeroMissing = rows.filter(r => !r.cur.error && r.curStats.missing.length === 0).length;
  const refZeroMissing = rows.filter(r => r.ref.status === 'art' && r.refStats.missing.length === 0).length;
  const curNarrowFit = rows.filter(r => !r.narrow.error && r.narrow.width <= r.item.narrowCols).length;
  const refNarrowFit = rows.filter(r => r.ref.status === 'art' && r.refStats.width <= r.item.narrowCols).length;
  const refTotalWarnings = rows.reduce((s, r) => s + (r.ref.warnings?.length ?? 0), 0);
  const curTotalWarnings = rows.reduce((s, r) => s + (r.cur.warnings?.length ?? 0), 0);

  // 1. Write docs/eval-complex.md
  const md = [
    '# Complex diagram comparison (Meruni vs lovely-mermaid 0.3.3)',
    '',
    `These ${totalCases} complex Mermaid examples cover all ${kinds.length} diagram types. They compare the native Meruni renderer with the frozen offline \`lovely-mermaid@0.3.3\` baseline. See the [side-by-side color preview](eval-complex.html). The inputs and baseline are in \`fixtures/eval/\`.`,
    '',
    '## Summary',
    '',
    '| Metric | lovely-mermaid 0.3.3 | Meruni (current) | Notes |',
    '| --- | ---: | ---: | --- |',
    `| Rendered | ${rows.filter(r => r.ref.status === 'art').length} / ${totalCases} | ${rows.filter(r => !r.cur.error).length} / ${totalCases} | All ${kinds.length} types (the reference lacks Gantt and XY charts) |`,
    `| All required elements present | ${refZeroMissing} / ${totalCases} | ${curZeroMissing} / ${totalCases} | Each case uses \`mustContain\` to check nodes, labels, attributes, and branch names |`,
    `| Within narrow width | ${refNarrowFit} / ${totalCases} | ${curNarrowFit} / ${totalCases} | \`lovely-mermaid\` does not reflow, so only its natural width counts |`,
    `| Total warnings | ${refTotalWarnings} | ${curTotalWarnings} | Meruni reports omitted icons, static animation steps, and explicit collapse |`,
    '',
    '## Results by case',
    '',
    '| Case | Type | lovely-mermaid (W×H / warnings / missing) | Meruni (W×H / warnings / missing) | Meruni narrow layout | Time (lovely vs Meruni, ms) |',
    '| --- | --- | --- | --- | --- | --- |',
  ];

  for (const r of rows) {
    const refSummary = r.ref.status === 'art'
      ? `${r.refStats.width}×${r.refStats.rows} / ${r.ref.warnings.length} / ${r.refStats.missing.length}`
      : `Unsupported (\`${r.ref.status}\`)`;
    const curSummary = r.cur.error
      ? `Error (\`${r.cur.error.code}\`)`
      : `${r.curStats.width}×${r.curStats.rows} / ${r.cur.warnings.length} / ${r.curStats.missing.length}`;
    const narrowSummary = r.narrow.error
      ? `${r.item.narrowCols} columns → Error (\`${r.narrow.error.code}\`)`
      : `${r.item.narrowCols} columns → ${r.narrow.width}×${r.narrow.lines.length}`;
    const speedSummary = r.ref.medianMs != null && r.curMedianMs != null
      ? `${r.ref.medianMs.toFixed(3)} vs ${r.curMedianMs.toFixed(3)} (${(r.ref.medianMs / r.curMedianMs).toFixed(1)}×)`
      : `— vs ${r.curMedianMs?.toFixed(3) ?? '-'}`;
    md.push(`| [${r.item.id}](#${r.item.id}) | ${r.item.kind} | ${refSummary} | ${curSummary} | ${narrowSummary} | ${speedSummary} |`);
  }

  md.push('', '## Verification commands', '', '```sh', `# Check invariants for all ${totalCases} examples offline without npm packages.`, 'node scripts/eval-complex.mjs --check', '', '# Print the comparison and regenerate the Markdown and HTML previews.', 'node scripts/eval-complex.mjs --write-docs', '', '# Optional: recapture the lovely-mermaid@0.3.3 baseline.', 'ref_dir=$(mktemp -d)', 'npm install --prefix "$ref_dir" --ignore-scripts --no-audit lovely-mermaid@0.3.3', 'node scripts/eval-complex.mjs --refresh-ref "$ref_dir/node_modules/lovely-mermaid" --write-docs', '```', '', '## Rendered examples', '');

  for (const r of rows) {
    md.push(`### ${r.item.id}`);
    md.push('');
    md.push(`**${r.item.title}** (${r.item.kind}) — ${r.item.focus}. Source: [${r.item.id}.mmd](../fixtures/eval/${r.item.id}.mmd)`);
    md.push('');
    if (r.ref.status === 'art') {
      const missNote = r.refStats.missing.length > 0
        ? `; missing from reference: ${r.refStats.missing.map(s => `\`${s}\``).join(', ')}`
        : '';
      md.push(`- \`lovely-mermaid@0.3.3\`: ${r.refStats.width}×${r.refStats.rows} (cells: ${r.refStats.cells}, crossings: ${r.refStats.crossings}, bends: ${r.refStats.bends}, warnings: ${r.ref.warnings.length}${missNote})`);
    } else {
      md.push(`- \`lovely-mermaid@0.3.3\`: Unsupported diagram type (returned \`${r.ref.status}\`)`);
    }
    if (r.cur.error) {
      md.push(`- \`Meruni\`: Error (\`${r.cur.error.code}\`: ${r.cur.error.message})`);
    } else {
      const narrowNote = r.narrow.error
        ? `at ${r.item.narrowCols} columns, returned \`${r.narrow.error.code}\``
        : `at ${r.item.narrowCols} columns, reflows to ${r.narrow.width}×${r.narrow.lines.length}`;
      md.push(`- \`Meruni\`: ${r.curStats.width}×${r.curStats.rows} (cells: ${r.curStats.cells}, crossings: ${r.curStats.crossings}, bends: ${r.curStats.bends}, legends: ${r.curStats.legends}, warnings: ${r.cur.warnings.length}); ${narrowNote}`);
    }
    md.push('');
    if (r.ref.status === 'art') {
      md.push('`lovely-mermaid@0.3.3` output:');
      md.push('');
      md.push('```text');
      md.push(...r.ref.lines);
      md.push('```');
      md.push('');
    }
    md.push('`Meruni` output:');
    md.push('');
    md.push('```text');
    md.push(...(r.cur.error ? [`${r.cur.error.code}: ${r.cur.error.message}`] : r.cur.lines));
    md.push('```');
    md.push('');
  }

  writeFileSync(new URL('eval-complex.md', DOCS_DIR), md.join('\n'), 'utf8');

  // 2. Write docs/eval-complex.html
  const filterButtons = [
    `<button class="filter-btn active" type="button" data-kind="all">All (${rows.length})</button>`,
    ...kinds.map(k => `<button class="filter-btn" type="button" data-kind="${escHtml(k)}">${escHtml(k)} (${rows.filter(r => r.item.kind === k).length})</button>`),
  ].join('');

  const cardsHtml = rows.map((r, idx) => {
    const stack = Math.max(r.refStats.width, r.curStats.width) > 48;
    const refArt = r.ref.status === 'art';
    const refMissHtml = refArt && r.refStats.missing.length
      ? `<div class="note-bar note-bar--miss">Missing from reference (${r.refStats.missing.length}): ${r.refStats.missing.map(m => `<code>${escHtml(m)}</code>`).join(' ')}</div>`
      : '';
    const refWarnHtml = refArt && r.ref.warnings.length
      ? `<div class="note-bar note-bar--warn">Reference warnings (${r.ref.warnings.length}): ${r.ref.warnings.map(escHtml).join(' | ')}</div>`
      : '';
    const curOk = !r.cur.error;
    const narrowOk = !r.narrow.error && r.narrowStats != null;
    const curWarnings = curOk ? r.cur.warnings : [];
    const curWarnHtml = curWarnings.length
      ? `<div class="note-bar note-bar--warn">Meruni diagnostics (${curWarnings.length}): ${curWarnings.map(escHtml).join(' | ')}</div>`
      : '';
    const speedBadge = r.ref.medianMs != null && r.curMedianMs != null
      ? `${r.ref.medianMs.toFixed(2)}ms → ${r.curMedianMs.toFixed(2)}ms (${(r.ref.medianMs / r.curMedianMs).toFixed(1)}×)`
      : (r.curMedianMs != null ? `Meruni ${r.curMedianMs.toFixed(2)}ms` : '');
    const hasNarrowDiff = curOk && narrowOk && (r.narrow.width !== r.cur.width || r.narrow.lines.length !== r.cur.lines.length);
    const narrowToggle = !curOk
      ? `<span class="narrow-ok">Render error (${escHtml(r.cur.error.code)})</span>`
      : !narrowOk
        ? `<span class="narrow-ok">Narrow ${r.item.narrowCols} columns: ${escHtml(r.narrow.error.code)}</span>`
        : hasNarrowDiff
          ? `<div class="mode-switch"><button type="button" class="mode-btn active" data-mode="natural">Natural width (${r.cur.width}×${r.cur.lines.length})</button><button type="button" class="mode-btn" data-mode="narrow">Narrow: ${r.item.narrowCols} columns (${r.narrow.width}×${r.narrow.lines.length})</button></div>`
          : `<span class="narrow-ok">Natural width ≤ ${r.item.narrowCols} columns</span>`;
    const curMetaNatural = curOk
      ? `${r.curStats.width}×${r.curStats.rows} · crossings: ${r.curStats.crossings} · bends: ${r.curStats.bends} · warnings: ${curWarnings.length} · missing: ${r.curStats.missing.length}`
      : `Error (${r.cur.error.code})`;
    const curMetaNarrow = narrowOk
      ? `${r.narrowStats.width}×${r.narrowStats.rows} (limit: ${r.item.narrowCols} columns) · crossings: ${r.narrowStats.crossings} · bends: ${r.narrowStats.bends} · missing: ${r.narrowStats.missing.length}`
      : `Error (${r.narrow.error?.code ?? 'error'})`;
    const curBodyHtml = curOk
      ? `<pre class="art" data-view="natural"><code>${renderSpansHtml(r.cur.spans)}</code></pre>`
      : `<div class="note-bar note-bar--miss">Meruni returned <code>${escHtml(r.cur.error.code)}</code>: ${escHtml(r.cur.error.message)}</div>`;
    const refMetaText = refArt
      ? `${r.refStats.width}×${r.refStats.rows} · crossings: ${r.refStats.crossings} · bends: ${r.refStats.bends} · warnings: ${r.ref.warnings.length} · missing: ${r.refStats.missing.length}`
      : `Unsupported diagram type (${r.ref.status})`;
    const refBodyHtml = refArt
      ? `<pre class="art"><code>${renderSpansHtml(r.ref.spans)}</code></pre>`
      : `<div class="note-bar note-bar--miss">lovely-mermaid@0.3.3 does not support <code>${escHtml(r.item.kind)}</code> and returned <code>${escHtml(r.ref.status)}</code>.</div>`;

    return `
<section class="case-card" id="${escHtml(r.item.id)}" data-kind="${escHtml(r.item.kind)}">
  <div class="case-head">
    <div>
      <span class="badge badge--kind">${escHtml(r.item.kind)}</span>
      <span class="case-index">#${idx + 1}</span>
      <h2>${escHtml(r.item.title)} <code class="case-id">${escHtml(r.item.id)}</code></h2>
      <p class="case-focus">${escHtml(r.item.focus)}</p>
    </div>
    <div class="case-actions">
      ${speedBadge ? `<span class="badge badge--speed">${escHtml(speedBadge)}</span>` : ''}
      ${narrowToggle}
    </div>
  </div>
  <div class="pair ${stack ? 'pair--stack' : ''}">
    <div class="pane pane--ref">
      <div class="pane-head">
        <span class="pane-title pane-title--ref">lovely-mermaid 0.3.3</span>
        <span class="pane-meta">${refMetaText}</span>
      </div>
      ${refBodyHtml}
      ${refMissHtml}${refWarnHtml}
    </div>
    <div class="pane pane--cur">
      <div class="pane-head">
        <span class="pane-title pane-title--cur">Meruni (current)</span>
        <span class="pane-meta" data-meta-natural="${escHtml(curMetaNatural)}" data-meta-narrow="${escHtml(curMetaNarrow)}">${escHtml(curMetaNatural)}</span>
      </div>
      ${curBodyHtml}
      ${hasNarrowDiff ? `<pre class="art" data-view="narrow" hidden><code>${renderSpansHtml(r.narrow.spans)}</code></pre>` : ''}
      ${curWarnHtml}
    </div>
  </div>
  <details class="src-box">
    <summary>Mermaid source (fixtures/eval/${escHtml(r.item.id)}.mmd)</summary>
    <pre><code>${escHtml(r.source.trimEnd())}</code></pre>
  </details>
</section>`;
  }).join('\n');

  const html = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Meruni vs lovely-mermaid 0.3.3 · Complex diagram comparison</title>
<style>
:root { color-scheme: dark; --bg: #0f141c; --panel: #171e2a; --card: #1b2331; --term: #121720; --border: #2a3446; --ink: #e4ebf5; --muted: #9aa8be; --ref: #f0a78a; --cur: #73dbba; --warn: #ffcb82; }
* { box-sizing: border-box; }
body { margin: 0; background: var(--bg); color: var(--ink); font: 15px/1.55 -apple-system, BlinkMacSystemFont, "PingFang SC", "Noto Sans CJK SC", system-ui, sans-serif; }
main { max-width: 78rem; margin: 0 auto; padding: 1.8rem 1.25rem 3.5rem; }
header h1 { margin: 0 0 0.45rem; font-size: 1.65rem; }
header p { margin: 0 0 1.2rem; color: var(--muted); }
.summary-grid { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 0.8rem; margin: 0 0 1.35rem; }
@media (max-width: 820px) { .summary-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
.stat { background: var(--panel); border: 1px solid var(--border); border-radius: 10px; padding: 0.85rem 1rem; }
.stat-label { font-size: 0.78rem; color: var(--muted); }
.stat-value { font-size: 1.3rem; font-weight: 700; margin: 0.15rem 0; color: var(--cur); }
.stat-sub { font-size: 0.8rem; color: var(--muted); }
.toolbar { display: flex; flex-wrap: wrap; gap: 0.45rem; align-items: center; margin: 0 0 1.3rem; position: sticky; top: 0; z-index: 10; background: rgba(15, 20, 28, 0.94); backdrop-filter: blur(8px); padding: 0.65rem 0; border-bottom: 1px solid var(--border); }
@media (max-width: 820px) { .toolbar { position: static; } }
.filter-btn, .mode-btn { cursor: pointer; border: 1px solid var(--border); background: var(--panel); color: var(--ink); border-radius: 999px; padding: 0.3rem 0.75rem; font: inherit; font-size: 0.82rem; }
.filter-btn.active, .mode-btn.active { background: #233b3b; border-color: var(--cur); color: var(--cur); font-weight: 600; }
.case-card { background: var(--card); border: 1px solid var(--border); border-radius: 12px; padding: 1rem 1.15rem 1.1rem; margin: 0 0 1.4rem; scroll-margin-top: 4.2rem; }
.case-card[hidden] { display: none; }
.case-head { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: flex-start; gap: 0.75rem; margin-bottom: 0.8rem; }
.case-head h2 { margin: 0.25rem 0 0.2rem; font-size: 1.1rem; line-height: 1.35; }
.case-id { font-family: "SF Mono", ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; font-size: 0.78rem; color: var(--muted); font-weight: 400; margin-left: 0.35rem; }
.case-index { font-family: "SF Mono", ui-monospace, monospace; font-size: 0.78rem; color: var(--muted); margin-left: 0.35rem; }
.case-focus { margin: 0; font-size: 0.88rem; color: var(--muted); }
.case-actions { display: flex; flex-wrap: wrap; gap: 0.45rem; align-items: center; }
.badge { display: inline-block; padding: 0.14rem 0.55rem; border-radius: 6px; font-size: 0.76rem; font-family: "SF Mono", ui-monospace, monospace; }
.badge--kind { background: #243044; color: #9ec0eb; }
.badge--speed { background: #1e2f2d; color: var(--cur); border: 1px solid #2b4a45; }
.narrow-ok { font-size: 0.78rem; color: var(--muted); }
.mode-switch { display: inline-flex; gap: 0.35rem; }
.pair { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 0.9rem; align-items: start; }
.pair--stack { grid-template-columns: 1fr; }
@media (max-width: 900px) { .pair { grid-template-columns: 1fr; } }
.pane { min-width: 0; background: var(--term); border: 1px solid var(--border); border-radius: 8px; overflow: hidden; }
.pane--ref { border-top: 3px solid #c97a5b; }
.pane--cur { border-top: 3px solid #4fb39a; }
.pane-head { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 0.4rem; padding: 0.45rem 0.75rem; background: #1c2432; border-bottom: 1px solid var(--border); font-size: 0.8rem; }
.pane-title { font-weight: 600; }
.pane-title--ref { color: var(--ref); }
.pane-title--cur { color: var(--cur); }
.pane-meta { font-family: "SF Mono", ui-monospace, monospace; font-size: 0.75rem; color: var(--muted); }
pre.art { margin: 0; padding: 0.7rem 0.85rem; overflow-x: auto; overflow-y: hidden; font: 13.5px/1.22 "SF Mono", ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; font-variant-ligatures: none; }
pre.art[hidden] { display: none; }
pre.art code { display: inline-block; font: inherit; }
pre.art .ln { display: block; height: 1.22em; line-height: 1.22em; white-space: pre; }
pre.art .b, pre.art .e { display: inline-block; line-height: 1.22em; transform: scaleY(1.1); transform-origin: center; }
pre.art i.w { font-style: normal; display: inline-block; width: 2ch; text-align: center; line-height: 1; vertical-align: baseline; }
.b { color: #90a9c9; } .e { color: #73dbba; } .l { color: #ffcb82; } .h, .t { color: #f3f6fa; } .h { font-weight: 700; }
.note-bar { padding: 0.42rem 0.75rem; border-top: 1px solid var(--border); font-size: 0.78rem; line-height: 1.45; }
.note-bar--miss { background: #291d1d; color: #f6b8a6; }
.note-bar--warn { background: #262219; color: var(--warn); }
.note-bar code { font-family: "SF Mono", ui-monospace, monospace; background: rgba(255, 255, 255, 0.08); padding: 0.05rem 0.3rem; border-radius: 4px; }
.src-box { margin-top: 0.75rem; font-size: 0.84rem; }
.src-box summary { cursor: pointer; color: #9ec0eb; }
.src-box pre { margin: 0.45rem 0 0; padding: 0.65rem 0.8rem; background: #121720; border: 1px solid var(--border); border-radius: 6px; overflow-x: auto; font: 12.5px/1.45 "SF Mono", ui-monospace, monospace; font-variant-ligatures: none; color: #cfd9e8; }
</style>
</head>
<body>
<main>
  <header>
    <h1>Meruni vs lovely-mermaid 0.3.3 · Complex diagram comparison</h1>
    <p>Compare ${totalCases} complex examples across all ${kinds.length} Mermaid diagram types. Switch between natural and narrow layouts to compare frozen <code>lovely-mermaid@0.3.3</code> output with the native <code>Meruni</code> renderer. Generated by <code>node scripts/eval-complex.mjs --write-docs</code>.</p>
  </header>
  <section class="summary-grid" aria-label="Summary statistics">
    <div class="stat"><div class="stat-label">Coverage</div><div class="stat-value">${totalCases} cases / ${kinds.length} types</div><div class="stat-sub">Meruni rendered all; reference rendered ${rows.filter(r => r.ref.status === 'art').length}/${totalCases}</div></div>
    <div class="stat"><div class="stat-label">All required elements present</div><div class="stat-value">${curZeroMissing}/${totalCases} vs ${refZeroMissing}/${totalCases}</div><div class="stat-sub">Meruni vs lovely-mermaid</div></div>
    <div class="stat"><div class="stat-label">Within narrow width</div><div class="stat-value">${curNarrowFit}/${totalCases} vs ${refNarrowFit}/${totalCases}</div><div class="stat-sub">Meruni reflows and wraps at word boundaries</div></div>
    <div class="stat"><div class="stat-label">Total parse warnings</div><div class="stat-value">${curTotalWarnings} vs ${refTotalWarnings}</div><div class="stat-sub">Meruni reports features it cannot draw</div></div>
  </section>
  <nav class="toolbar" aria-label="Filter by diagram type">${filterButtons}</nav>
  ${cardsHtml}
</main>
<script>
document.querySelectorAll('.filter-btn').forEach(btn => {
  btn.addEventListener('click', () => {
    document.querySelectorAll('.filter-btn').forEach(b => b.classList.remove('active'));
    btn.classList.add('active');
    const kind = btn.dataset.kind;
    document.querySelectorAll('.case-card').forEach(card => {
      card.hidden = kind !== 'all' && card.dataset.kind !== kind;
    });
  });
});
document.querySelectorAll('.case-card').forEach(card => {
  const buttons = card.querySelectorAll('.mode-btn');
  if (!buttons.length) return;
  const meta = card.querySelector('.pane--cur .pane-meta');
  buttons.forEach(btn => {
    btn.addEventListener('click', () => {
      const mode = btn.dataset.mode;
      buttons.forEach(b => b.classList.toggle('active', b === btn));
      card.querySelectorAll('.pane--cur pre.art').forEach(pre => {
        pre.hidden = pre.dataset.view !== mode;
      });
      if (meta) meta.textContent = mode === 'narrow' ? meta.dataset.metaNarrow : meta.dataset.metaNatural;
    });
  });
});
</script>
</body>
</html>
`;

  writeFileSync(new URL('eval-complex.html', DOCS_DIR), html, 'utf8');
  console.log('Generated docs/eval-complex.md and docs/eval-complex.html');
}
