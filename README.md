# Meruni

Meruni lays out Mermaid diagrams on a character grid. Embed it in an editor, terminal, Markdown renderer, or AI agent to draw within a row and column budget and map the cell under the cursor back to a node, edge, or source range. The Zig core never queries the terminal size, starts a subprocess, or needs a browser or network connection.

This example uses Chinese labels to show how wide characters fit in 26 columns and 3 rows: `flowchart LR; A[客户端] -->|请求| B[服务端]`.

```text
┌────────┐ 请求 ┌────────┐
│ 客户端 ├─────▶│ 服务端 │
└────────┘      └────────┘
```

[Getting started](#getting-started) · [Host integration](#host-integration) · [Gallery](docs/gallery.md) · [Syntax coverage](docs/syntax-parity.md) · [Core design](docs/core-design.md) · [Acceptance tests](docs/acceptance.md) · [Changelog](CHANGELOG.md)

## Choosing an API

| Task | Call | Keep |
| --- | --- | --- |
| Generate a single preview | `render` | `Frame` for text, roles, styles, links, and diagnostics |
| Resize a window | `parse` once, then call `diagram.layout` with each new viewport | `Diagram` for the read-only model and original source |
| Size a floating window, hit-test, or jump to source | `layout.size`, `layout.hitTest`, `layout.element` | `Layout` for actual dimensions, regions, and paths |
| Redraw or change themes | `layout.render` to redraw, or reuse existing spans to recolor | `Layout` to redraw, just `Frame` to recolor |

The CLI and native bindings share one core. The host extracts code blocks, measures the window, chooses a theme, and handles layout failures. APIs and ABIs may change during 0.x. Pin a version and use matching headers, type declarations, and libraries. Check `protocol_version` before reading CLI JSON.

## Getting started

Zig projects can [import the source package](#zig). For the CLI or native libraries, use a prebuilt archive without installing Zig.

### Prebuilt archives

Download an archive and `SHA256SUMS.txt` from the same [GitHub release](https://github.com/weihyo/meruni/releases). If your version or platform is unavailable, [build from source](#build-from-source).

| Platform | Filename suffix | Included interfaces |
| --- | --- | --- |
| macOS | Apple Silicon: `aarch64-macos.tar.gz`; Intel: `x86_64-macos.tar.gz` | CLI, C, Node-API, LuaJIT, Lua 5.4 |
| Linux (glibc) | `x86_64-linux-gnu.tar.gz`, `aarch64-linux-gnu.tar.gz` | Same as macOS |
| Windows x86-64 | `x86_64-windows-gnu.zip` | CLI, C (DLL and import library), LuaJIT / Neovim |

Before extracting, compare the archive’s SHA-256 digest with the entry for **the same filename**. In the download directory, run `shasum -a 256 filename` on macOS, `sha256sum filename` on Linux, or `Get-FileHash filename -Algorithm SHA256` in PowerShell.

From the extracted directory, render the request diagram shown above:

```sh
./bin/meruni --columns 26 --rows 3 fixtures/request.mmd
```

```powershell
.\bin\meruni.exe --columns 26 --rows 3 fixtures\request.mmd
```

For CLI use alone, copy the executable from `bin` to a directory on your `PATH`. See [Host integration](#host-integration) for native library paths and loading instructions.

### Loading the module in Neovim

Plugins can download just `meruni-luajit-<tag>-<target>.so` (`.dll` on Windows) from [GitHub Releases](https://github.com/weihyo/meruni/releases). The target is the suffix in the table above without `.tar.gz` or `.zip`. For example, Apple Silicon uses `meruni-luajit-v0.1.1-aarch64-macos.so`. The standalone module is byte-for-byte identical to the LuaJIT module in the archive. It requires no LuaRocks, Node.js, or Zig.

Pin the version and platform-specific SHA-256 digest in your plugin. Verify the file before loading it. Store each version separately to avoid overwriting a loaded DLL on Windows. If you redistribute the module, include `meruni-licenses.txt` from the same release.

```lua
-- Use the absolute path to the verified module. No renaming or package.cpath changes are needed.
local function load_meruni(path)
  assert(jit, 'Meruni requires a LuaJIT build of Neovim')
  return assert(package.loadlib(path, 'luaopen_meruni_native'))()
end
```

On Windows, the module uses Neovim’s `lua51.dll`. Do not load the C library `meruni.dll` or the standalone Lua 5.4 module into Neovim.

### Build from source

From the repository root, use the Zig version in [build.zig.zon](build.zig.zon). Shared libraries require the system C library. The build downloads no dependencies. Unix builds the CLI and all shared libraries by default. Windows builds only the CLI and C ABI by default. Use `zig build -Dbindings=true` to include LuaJIT on Windows. To build individual targets, use `zig build cli`, `zig build abi`, or `zig build lua`. Only Unix supports `zig build node` and `zig build lua54`. With `-Dbindings=false`, the default build installs only the CLI and C ABI.

```sh
zig build --release=safe
zig-out/bin/meruni --version
zig-out/bin/meruni --columns 26 --rows 3 fixtures/request.mmd
zig-out/bin/meruni --ansi < fixtures/request.mmd
zig-out/bin/meruni --json --columns 120 < fixtures/sequence.mmd
```

Omit `--columns` and `--rows` for natural dimensions. Pass a file path or `-` for input. See `--help` for all options. The request diagram naturally takes 27 columns. At 26, the edge shortens by one cell. At 25, the content no longer fits, so the CLI reports `no_fit` and exits with status 2.

## Coverage

Meruni supports a subset of Mermaid syntax for eleven diagram types. See [Syntax coverage](docs/syntax-parity.md) for limitations and differences from the reference renderer.

| Diagram | Examples | Supported features |
| --- | --- | --- |
| Flowchart | [Multiple endpoints](fixtures/flow-multi-endpoints.mmd), [named edges](fixtures/flow-edge-steps.mmd) | Four directions, chains, splits and joins, back edges, self-loops, nested subgraphs, explicit `view: collapsed`, mixed-direction routing across frames, multiline Markdown labels, shapes, endpoints, edge IDs, styles, and links |
| Sequence | [Request and reply](fixtures/sequence.mmd), [groups and lifetimes](fixtures/sequence-roles.mmd) | Participant types and aliases, solid and dashed lines, bidirectional and asynchronous messages, self-messages, notes, activation, configurable numbering ranges and steps, control fragments, creation, and destruction |
| Pie | [Proportional bars](fixtures/pie.mmd) | Titles, nonnegative values, tiny shares, and `showData`. Bars can shrink and names can wrap in narrow views. |
| State | [Parallel regions](fixtures/state-parallel.mmd), [cross-level transitions](fixtures/state-cross-scopes.mmd) | Start and end pseudostates, aliases, composite states and notes, parallel regions, choices, forks, joins, cross-level member ports, and node styles |
| Class | [Relationships](fixtures/class.mmd), [namespaces](fixtures/class-namespace.mmd) | Members, stereotypes, notes, generics, aliases, markers at both ends, multiplicities, styles, and links |
| Entity relationship | [Cardinalities](fixtures/er.mmd), [groups](fixtures/er-groups.mmd) | Quoted names, aliases, attributes and comments, composite keys, symbolic and textual cardinalities, cycles, parallel relationships, and group directions |
| Mind map | [Indentation levels](fixtures/mindmap.mmd) | Indented trees, shape labels, node classes, and multiline text. Omitted icons produce warnings. |
| Timeline | [Periods and events](fixtures/timeline.mmd) | Titles, sections, periods, multiple events, continuation lines, and quoted delimiters |
| Git graph | [Branches and merges](fixtures/gitgraph.mmd) | `LR`/`TB`/`BT`, main branch names, branch ordering, checkout, merge, cherry-pick, tags, and commit types `●` / `◉` / `⊗` |
| Gantt | [Quarterly release](fixtures/eval/gantt-release-schedule.mmd) | Titles, sections, `done`/`active`/`crit`/`milestone`, dates, durations, multiple `after` dependencies, and narrow layouts |
| XY chart | [Throughput and latency](fixtures/eval/xychart-throughput-latency.mmd) | `xychart`/`xychart-beta`, categorical or numeric X axis, automatic or explicit Y scale, bars with 1/8-cell resolution, and line overlays |

### Reading a diagram

- [Splits and joins](fixtures/flow-merge.mmd): `╪` marks a crossing of two paths or a path and a frame. Continue straight through it. `┼` marks a junction. Labels sit beside their edges when possible and otherwise appear below the diagram. Legend numbering starts at 1. `linkStyle` indexes expanded edges in source order starting at 0.
- [Many-to-many edges](fixtures/flow-multi-4x4.mmd): each endpoint pair has its own path. With an 80-column budget, a plain 8×8 LR layout favors fewer crossings and uses 77 columns. At 45 columns it reuses tracks for disjoint segments at the cost of more crossings.
- [Animation steps](fixtures/flow-edge-steps.mmd): steps appear as static edge labels. In text mode the CLI sends warnings to stderr and only the diagram to stdout. JSON and native objects return warnings in `diagnostics` with source byte ranges when available.

### Viewports and resource limits

Both `columns` and `rows` are optional. An omitted axis is unbounded. Zero means no space. The layout engine may shorten edges, wrap text, compress tracks, or rearrange independent regions. It never truncates labels or collapses subgraphs implicitly. It returns `no_fit` if the diagram cannot fit and `layout_unsupported` if it cannot preserve connections or ownership. Widths use Unicode grapheme clusters. Terminal fonts may display emoji at different widths.

Viewports do not change resource limits. Defaults are 4096 input bytes and 65536 cells per canvas. Set `Run.limits` in Zig, `meruni_options.limits` after initialization in C, or `limits` in Node and Lua options. The CLI accepts `--max-input-bytes` and `--max-cells`. Failures report `limit_exceeded` and identify the budget. See [Resource limits](docs/core-design.md#failures-and-resource-limits).

## Host integration

### Zig

Run `zig build run` from `examples/zig` in the checkout. This standalone project uses a relative path to the local source by default. [main.zig](examples/zig/main.zig) parses the request diagram once, then measures and renders it at 27 and 26 columns.

In your own Zig project, choose a release tag and use `zig fetch` to record the source URL and content hash in `build.zig.zon`. For example:

```sh
zig fetch --save=meruni https://github.com/weihyo/meruni/archive/refs/tags/v0.1.1.tar.gz
```

In your [build.zig](examples/zig/build.zig), import the [meruni module](src/meruni.zig) with your existing target and optimization level:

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

### C

The C, Node.js, and Lua paths below assume a source build. For prebuilt archives, run from the extracted root and omit `zig-out/`.

Use [meruni.h](include/meruni.h) and the shared library from the same build. On Linux and macOS, link `libmeruni` from `zig-out/lib`. On Windows, link `meruni.lib` from `zig-out/lib` and put `zig-out/bin/meruni.dll` next to your application. Constructors return 1 on success or 0 on failure and clear the output handle on failure. Pass `NULL` for defaults. To override options, call `meruni_options_init` before setting fields such as `has_columns` and `columns`. Strings carry lengths and may lack a trailing NUL. The [C example](examples/demo.c) releases the diagram and layout early and reads text from the frame.

### Node.js and Lua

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

Node and Lua callers can explicitly `close()` a `Diagram` or `Layout`. Repeated closes are harmless. Other operations return `invalid_argument` after closing. A `Frame` is a plain host value and needs no cleanup. Pass `palette: 'standard'` or `'truecolor'` to include `ansi` in the frame. See the [TypeScript example](examples/demo.cts), [type declarations](examples/meruni-native.d.cts), and [Lua example](examples/demo.lua).

### Frames and JSON

With `--json`, the CLI prints `{"protocol_version":2,"frame":{…}}` on success. On core failure it prints `{"protocol_version":2,"error":{…}}` and exits with status 2. Argument and file errors go to stderr. C, Node, and Lua use neither JSON transport nor a protocol version field.

- `frame.width`, `height`, and hit coordinates count cells from the top left. Each entry in `lines` contains `text` and `spans`.
- JSON, Node, and Lua spans are `[start, end, role, style?]`. The first two values delimit a line-relative UTF-8 byte range `[start, end)`, not cells or JavaScript string indices. Zig and C expose named fields.
- `style` is a zero-based index into `styles` for `classes` and an optional `href`. In Lua, read a present style with `frame.styles[span[4] + 1]`. Class definitions live in `definitions`. The core never follows links or runs callbacks.
- `diagnostics` contains notices on success. On failure, `error` includes `stage`, `code`, and `message` and may include a `range`, constrained axis, or budget details. Source ranges also use zero-based UTF-8 byte offsets.

## Verification

```sh
zig build fmt-check
zig build test
./verify.sh --release=safe
zig build bench
```

Only Zig is needed for `zig build test` and `zig build fmt-check`. See `make help` for shortcuts. Full acceptance also requires Node.js 24+, Python 3.10+, and Neovim with LuaJIT. Install Lua 5.4 or set `LUA54=/path/to/lua5.4` to test the standalone module. The script reports a skip if the host is missing. Tests never overwrite checked-in expectations. `zig build bench` measures in-memory rendering time. See [Acceptance tests](docs/acceptance.md).

### Reference projects

```mermaid
flowchart TD
    grok[Grok CLI] -->|Original TypeScript port| lovely[lovely-mermaid]
    grok -.->|Design reference| meruni[Meruni]
    lovely -.->|Layout reference and offline comparison| meruni
    codex[Codex CLI] -.->|Design reference| meruni
```

- [Grok CLI Mermaid renderer](https://github.com/xai-org/grok-build/blob/2bdd1d6a6369de0e8c68132ea4539e9abd9e14a8/crates/codegen/xai-grok-markdown/src/mermaid.rs): layered layout, crossing reduction, and long-label wrapping. See [Grok CLI and lovely-mermaid](docs/syntax-parity.md#grok-cli-and-lovely-mermaid).
- [lovely-mermaid](https://github.com/xl0/lovely-mermaid): terminal layout reference and pinned offline comparison.
- [OpenAI Codex’s codex-mermaid](https://github.com/openai/codex/tree/rust-v0.177.4/codex-rs/mermaid): narrow layouts, edge validation, and fallback to source when terminal previews fail. See [Comparison on the same examples](docs/syntax-parity.md#comparison-with-codex-mermaid).

None of these projects participates in building or rendering with Meruni. The following commands compare only `lovely-mermaid`:

```sh
ref_dir=$(mktemp -d)
npm install --prefix "$ref_dir" --ignore-scripts --no-audit lovely-mermaid@0.3.3
node scripts/compare-reference.mjs "$ref_dir/node_modules/lovely-mermaid"
```

The comparison checks both matching layouts and known differences. Meruni preserves ER field comments and class namespaces and distinguishes Git branch crossings from merges, even where this prevents character-for-character matches. See [Acceptance tests](docs/acceptance.md) for counts, narrow layouts, and timings.

Run `python3 scripts/build-gallery.py` to rebuild the gallery and HTML from reviewed offline snapshots. Run `node scripts/eval-complex.mjs` to compare complex cases in `fixtures/eval/` with the frozen `lovely-mermaid@0.3.3` baseline offline. Add `--write-docs` to update the [report](docs/eval-complex.md) and [HTML comparison](docs/eval-complex.html). See also the [historical measurements](fixtures/verification.txt).

Open the [color preview](preview.html) and [complex diagram comparison](docs/eval-complex.html) locally in a browser. See [Release rehearsal](docs/acceptance.md#release-rehearsal) for platform coverage and archive verification.

Meruni uses the [MIT license](LICENSE). See [Third-party notices](THIRD_PARTY_NOTICES.md) for reference implementation and Unicode data licenses.
