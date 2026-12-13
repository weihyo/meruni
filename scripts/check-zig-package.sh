#!/usr/bin/env bash
# A path dependency alone cannot catch files omitted by build.zig.zon's .paths.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git archive --format=tar.gz --prefix=meruni/ -o "$tmp/meruni.tar.gz" HEAD
mkdir "$tmp/consumer"
(
  cd "$tmp/consumer"
  zig init --minimal
  zig fetch --save=meruni "$tmp/meruni.tar.gz"
)
cp examples/zig/*.zig "$tmp/consumer/"
cd "$tmp/consumer"
zig build run
