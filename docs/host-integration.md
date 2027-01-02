# Host integration

Guide to building Meruni from source, embedding its Zig, C, Node-API, LuaJIT / Neovim, and Lua 5.4 interfaces, and decoding CLI JSON frames.

## Build from source

From the repository root, use the Zig version in [build.zig.zon](../build.zig.zon). Shared libraries require the system C library. The build downloads no dependencies.

- Unix builds the CLI and all shared libraries by default.
- Windows builds only the CLI and C ABI by default. Pass `zig build -Dbindings=true` to include LuaJIT on Windows.
- Build individual targets with `zig build cli`, `zig build abi`, or `zig build lua`. Only Unix supports `zig build node` and `zig build lua54`. Pass `-Dbindings=false` to build only the CLI and C ABI.

```sh
zig build --release=safe
zig-out/bin/meruni --version
zig-out/bin/meruni --columns 26 --rows 3 fixtures/request.mmd
zig-out/bin/meruni --ansi < fixtures/request.mmd
zig-out/bin/meruni --json --columns 120 < fixtures/sequence.mmd
```

Omit `--columns` and `--rows` for natural dimensions. Pass a file path or `-` for input; see `--help` for all options. The request diagram naturally takes 27 columns. At 26, the edge shortens by one cell. At 25, the content no longer fits, so the CLI reports `no_fit` and exits with status 2.

## Loading the module in Neovim

Plugins can download `meruni-luajit-<tag>-<target>.so` (`.dll` on Windows) directly from [GitHub Releases](https://github.com/weihyo/meruni/releases), where `<target>` is the platform suffix without `.tar.gz` or `.zip` (for example `meruni-luajit-v0.1.1-aarch64-macos.so`). The standalone module is byte-for-byte identical to the LuaJIT module in the full archive and requires no LuaRocks, Node.js, or Zig.

Pin the version and platform-specific SHA-256 digest in your plugin and verify the file before loading it. Store each version separately to avoid overwriting a loaded DLL on Windows. If you redistribute the module, include `meruni-licenses.txt` from the same release.

```lua
-- Use the absolute path to the verified module. No renaming or package.cpath changes are needed.
local function load_meruni(path)
  assert(jit, 'Meruni requires a LuaJIT build of Neovim')
  return assert(package.loadlib(path, 'luaopen_meruni_native'))()
end
```

On Windows, the module uses Neovim's `lua51.dll`. Do not load the C library `meruni.dll` or the standalone Lua 5.4 module into Neovim.

## Zig

Run `zig build run` from `examples/zig` in the checkout. This standalone project uses a relative path to the local source by default. [main.zig](../examples/zig/main.zig) parses the request diagram once, then measures and renders it at 27 and 26 columns.

In your own Zig project, choose a release tag and use `zig fetch` to record the source URL and content hash in `build.zig.zon`:

```sh
zig fetch --save=meruni https://github.com/weihyo/meruni/archive/refs/tags/v0.1.1.tar.gz
```

In your [build.zig](../examples/zig/build.zig), import the [meruni module](../src/meruni.zig) with your existing target and optimization level:

```zig
const meruni = b.dependency("meruni", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("meruni", meruni.module("meruni"));
```

For a single preview, call `render`:

```zig
const std = @import("std");
const meruni = @import("meruni");

pub fn main() void {
    const run = meruni.Run{ .allocator = std.heap.page_allocator };
    const frame = switch (meruni.render(run, "flowchart LR; A --> B", .{ .columns = 40 })) {
        .ok => |f| f,
        .err => |e| return std.debug.print("{s}\n", .{e.info().code}),
    };
    defer frame.release();
    for (frame.lines()) |line| std.debug.print("{s}\n", .{line.text});
}
```

Release each successful result once. Parsing copies the input, a layout holds a reference to its diagram, and a frame owns its display data independently. Slices and iterators remain valid only while their owner lives. Keep the allocator backend alive until the last related object is destroyed. For ANSI output, call `meruni.ansi.format(allocator, frame, options)` on an existing frame and free the returned bytes with the same allocator.

## C

The C, Node.js, and Lua paths below assume a source build. For prebuilt archives, run from the extracted root and omit `zig-out/`.

Use [meruni.h](../include/meruni.h) and the shared library from the same build. On Linux and macOS, link `libmeruni` from `zig-out/lib`. On Windows, link `meruni.lib` from `zig-out/lib` and put `zig-out/bin/meruni.dll` next to your application. Constructors return `1` on success or `0` on failure and clear the output handle on failure. Pass `NULL` for defaults. To override options, call `meruni_options_init` before setting fields such as `has_columns` and `columns`. Strings carry lengths and may lack a trailing NUL. The [C example](../examples/demo.c) releases the diagram and layout early and reads text from the frame.

## Node.js and Lua

Node.js 24+ uses `zig-out/lib/meruni_native.node` (Node-API 10). Native calls return an object or `{ error }`. This example reuses one parse at two widths:

```js
const meruni = require('./zig-out/lib/meruni_native.node');
const doc = meruni.parse('flowchart LR; A[客户端] -->|请求| B[服务端]');
if (doc.error) throw new Error(doc.error.message);
try {
  for (const columns of [27, 26]) {
    const frame = doc.render({ columns, rows: 3 });
    if (frame.error) console.error(frame.error.code);
    else console.log(frame.lines.map(line => line.text).join('\n'));
  }
} finally {
  doc.close();
}
```

In Lua, load `require('meruni_native')` and call methods such as `doc:layout({columns = 26})` and `layout:render()`. For full archives or source builds, Neovim / LuaJIT searches `zig-out/lib/?.so` (`zig-out/bin/?.dll` on Windows). Standalone Lua 5.4 uses `zig-out/lib/lua54/?.so`. **The Lua ABIs are incompatible. Keep their search paths separate.**

Node and Lua callers can explicitly `close()` a `Diagram` or `Layout`. Repeated closes are harmless. Other operations return `invalid_argument` after closing. A `Frame` is a plain host value and needs no cleanup. Pass `palette: 'standard'` or `'truecolor'` to include `ansi` in the frame. See the [TypeScript example](../examples/demo.cts), [type declarations](../examples/meruni-native.d.cts), and [Lua example](../examples/demo.lua).

## Frames and JSON

With `--json`, the CLI prints `{"protocol_version":2,"frame":{…}}` on success. On core failure it prints `{"protocol_version":2,"error":{…}}` and exits with status 2. Argument and file errors go to `stderr`. C, Node, and Lua use neither JSON transport nor a protocol version field.

- `frame.width`, `height`, and hit coordinates count cells from the top left. Each entry in `lines` contains `text` and `spans`.
- JSON, Node, and Lua spans are `[start, end, role, style?]`. The first two values delimit a line-relative UTF-8 byte range `[start, end)`, not cells or JavaScript string indices. Zig and C expose named fields.
- `style` is a zero-based index into `styles` for `classes` and an optional `href`. In Lua, read a present style with `frame.styles[span[4] + 1]`. Class definitions live in `definitions`. The core never follows links or runs callbacks.
- `diagnostics` contains notices on success. On failure, `error` includes `stage`, `code`, and `message` and may include a `range`, constrained axis, or budget details. Source ranges also use zero-based UTF-8 byte offsets.

## Reading a diagram

- [Splits and joins](../fixtures/flow-merge.mmd): `╪` marks a crossing of two paths or a path and a frame; continue straight through it. `┼` marks a junction. Labels sit beside their edges when possible and otherwise appear below the diagram. Legend numbering starts at `1`. `linkStyle` indexes expanded edges in source order starting at `0`.
- [Many-to-many edges](../fixtures/flow-multi-4x4.mmd): each endpoint pair has its own path. With an 80-column budget, a plain 8×8 LR layout favors fewer crossings and uses 77 columns. At 45 columns it reuses tracks for disjoint segments at the cost of more crossings.
- [Animation steps](../fixtures/flow-edge-steps.mmd): steps appear as static edge labels. In text mode the CLI sends warnings to `stderr` and only the diagram to `stdout`. JSON and native objects return warnings in `diagnostics` with source byte ranges when available.

## Viewports and resource limits

Both `columns` and `rows` are optional. An omitted axis is unbounded; zero means no space. The layout engine may shorten edges, wrap text, compress tracks, or rearrange independent regions. It never truncates labels or collapses subgraphs implicitly. It returns `no_fit` if the diagram cannot fit and `layout_unsupported` if it cannot preserve connections or ownership. Widths use Unicode grapheme clusters; terminal fonts may display emoji at different widths.

Viewports do not change resource limits. Defaults are 4096 input bytes and 65536 cells per canvas. Set `Run.limits` in Zig, `meruni_options.limits` after initialization in C, or `limits` in Node and Lua options. The CLI accepts `--max-input-bytes` and `--max-cells`. Failures report `limit_exceeded` and identify the budget. See [Resource limits](core-design.md#failures-and-resource-limits).

## Local verification

```sh
zig build fmt-check
zig build test
mise install --locked
mise run verify
zig build bench
```

Only Zig is needed for `zig build test` and `zig build fmt-check`; see `mise tasks` for shortcuts. Full acceptance also requires Node.js 24+, Python 3.10+, and Neovim with LuaJIT (optional Lua 5.4 via `LUA54=/path/to/lua5.4`). See [Acceptance tests](acceptance.md) for platform coverage, release rehearsal, and offline reference comparisons.

[CI](../.github/workflows/ci.yml) runs the Ubuntu host checks and all cross-compilation targets even for a documentation-only change to this guide. Changes to bindings or examples also run native macOS and Windows verification. A successful cross-build does not show that a host can load the module.
