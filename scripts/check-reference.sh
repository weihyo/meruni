#!/usr/bin/env bash
# Compare with an isolated reference package, or explicitly refresh the baseline.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pkg=${REF_PKG:-}
if [[ -z "$pkg" ]]; then
  npm install --prefix "$tmp/ref" --ignore-scripts --no-audit "lovely-mermaid@${REF_VERSION:-0.3.3}"
  pkg="$tmp/ref/node_modules/lovely-mermaid"
fi
if [[ ${1:-} == --refresh ]]; then
  node scripts/eval-complex.mjs --refresh-ref "$pkg" --write-docs
else
  node scripts/compare-reference.mjs "$pkg"
  node scripts/audit-syntax.mjs "$pkg/dist/index.js" zig-out/bin/meruni "$tmp/audit"
  diff -u fixtures/parity/syntax-audit.tsv "$tmp/audit/syntax-audit.tsv"
  node scripts/probe-combinations.mjs "$pkg/dist/index.js" zig-out/bin/meruni
  node scripts/eval-complex.mjs --check
fi
