#!/usr/bin/env bash
# Run against the unpacked binaries, not the build tree used to produce them.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
cd "${1:-$repo/zig-out/release}"
if command -v sha256sum >/dev/null; then
  sha256sum -c SHA256SUMS.txt
else
  shasum -a 256 -c SHA256SUMS.txt
fi

case "$(uname -m)" in
  arm64 | aarch64) arch=aarch64 ;;
  x86_64) arch=x86_64 ;;
  *)
    echo "Unsupported CPU: $(uname -m)" >&2; exit 1
    ;;
esac
case "$(uname -s)" in
  Darwin)
    target=$arch-macos
    ext=tar.gz
    ;;
  Linux)
    target=$arch-linux-gnu
    ext=tar.gz
    ;;
  MINGW* | MSYS*)
    target=$arch-windows-gnu
    ext=zip
    ;;
  *)
    echo "Unsupported OS: $(uname -s)" >&2; exit 1
    ;;
esac

archives=(meruni-v*-"$target.$ext")
if [[ ${#archives[@]} != 1 || ! -f ${archives[0]} ]]; then
  echo "Expected one archive for $target" >&2
  exit 1
fi
archive=${archives[0]}
for asset in meruni-*; do
  if ! awk -v name="$asset" '$2 == name { found++ } END { exit found != 1 }' SHA256SUMS.txt; then
    echo "Missing or ambiguous checksum for $asset" >&2
    exit 1
  fi
done
dir=${archive%."$ext"}
version=${dir#meruni-v}
version=${version%-"$target"}
tmp=$(mktemp -d)
trap 'cd "$repo"; rm -rf "$tmp"' EXIT
if [[ $ext == zip ]]; then
  python -m zipfile -e "$archive" "$tmp"
  python=python
  native=bin/meruni_native.dll
else
  tar -xzf "$archive" -C "$tmp"
  python=python3
  native=lib/meruni_native.so
fi
standalone="$PWD/meruni-luajit-v$version-$target.${native##*.}"
cd "$tmp/$dir"
cmp "$standalone" "$native"
actual=$(bin/meruni --version)
if [[ "$actual" != "meruni $version" ]]; then
  echo "Expected meruni $version in $archive; got $actual" >&2
  exit 1
fi
bin/meruni --columns 26 --rows 3 fixtures/request.mmd
if [[ $ext == zip ]]; then
  zig cc -std=c11 -Iinclude examples/demo.c lib/meruni.lib -o bin/demo-c.exe
  bin/demo-c.exe
else
  zig cc -std=c11 -Iinclude examples/demo.c -Llib -lmeruni -Wl,-rpath,"$PWD/lib" -o bin/demo-c
  bin/demo-c
  node --experimental-strip-types examples/demo.cts
  if [[ -n ${LUA54:-} ]]; then
    MERUNI_REQUIRE_LUA54=1 LUA_CPATH="$PWD/lib/lua54/?.so" "$LUA54" examples/demo.lua >"$tmp/lua54.tsv"
    (cd "$repo" && python3 scripts/check-parity.py "$tmp/lua54.tsv")
    echo "Lua 5.4: packaged module passed"
  else
    echo "SKIP: set LUA54 to check the packaged Lua 5.4 module"
  fi
fi

# Use the downloaded filenames directly, without looking up a system module.
for module in "$PWD/$native" "$standalone"; do
  nvim --clean --headless -u NONE -i NONE -n -l examples/demo.lua "$module" >"$tmp/luajit.tsv"
  (cd "$repo" && "$python" -X utf8 scripts/check-parity.py "$tmp/luajit.tsv")
  echo "LuaJIT: ${module##*/} passed"
done
