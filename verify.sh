#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

zig build fmt-check install test "$@"
node --test scripts/metadata-diff.test.mjs
node tests/cli.mjs
node tests/geometry.mjs
node scripts/eval-complex.mjs --check
zig cc -std=c11 -Wall -Wextra -Werror -Izig-out/include examples/demo.c \
  -Lzig-out/lib -lmeruni -Wl,-rpath,"$PWD/zig-out/lib" -o zig-out/demo-c
zig-out/demo-c
node examples/demo.cts
nvim_lua=(nvim --clean --headless -u NONE -i NONE -n -l)
"${nvim_lua[@]}" tests/native.lua
# Check the pinned Lua records even when standalone Lua 5.4 is unavailable.
"${nvim_lua[@]}" examples/demo.lua "$PWD/zig-out/lib/meruni_native.so" >zig-out/luajit-parity.tsv
python3 scripts/check-parity.py zig-out/luajit-parity.tsv

# Lua 5.4 and LuaJIT have distinct module ABIs. Never resolve one through
# the other host's search path. An explicitly requested host must work.
if [[ -n "${LUA54:-}" ]]; then
  lua=$LUA54
elif command -v lua5.4 >/dev/null; then
  lua=lua5.4
elif command -v lua >/dev/null && lua -e 'assert(_VERSION == "Lua 5.4")' 2>/dev/null; then
  lua=lua
elif [[ "$(uname -s)" == Linux ]] && cc -Wall -Wextra -Werror examples/embed-lua54.c \
    -o zig-out/embed-lua54 -l:liblua5.4.so.0 2>/dev/null; then
  lua=zig-out/embed-lua54
else
  echo 'SKIP: no standalone Lua 5.4 host (set LUA54 to require this check).' >&2
  exit 0
fi
MERUNI_REQUIRE_LUA54=1 LUA_CPATH="$PWD/zig-out/lib/lua54/?.so" "$lua" examples/demo.lua >zig-out/lua-parity.tsv
python3 scripts/check-parity.py zig-out/lua-parity.tsv
echo 'Lua 5.4: text, roles, styles, diagnostics and viewport failures passed.'
