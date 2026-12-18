#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
npm install --prefix "$tmp" --ignore-scripts --no-audit typescript @types/node >/dev/null
node -e '
  const fs = require("node:fs");
  const path = require("node:path");
  const [repo, tmp] = process.argv.slice(1);
  fs.writeFileSync(path.join(tmp, "tsconfig.json"), JSON.stringify({
    extends: path.join(repo, "examples/tsconfig.json"),
    compilerOptions: { typeRoots: [path.join(tmp, "node_modules/@types")] },
  }, null, 2));
' "$repo" "$tmp"
"$tmp/node_modules/.bin/tsc" -p "$tmp/tsconfig.json"
