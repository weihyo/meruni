# Changelog

## Unreleased

## [0.1.3]

### Bug fixes

- Horizontal flowcharts with bypass edges now reserve enough column gap for embedded local edge labels, keep symmetric arrow spacing in RL layouts, align outer bypass tracks with their source ports, and sort horizontal ports on fallback to avoid crossings and detours.

## [0.1.2]

### Improvements

- Align shorter flowchart branches at their join and route long edges along the sides when space permits. Wrap labels beside vertical paths and reserve space only once for labels that span several columns of nodes.
- Preserve the layout of independent flowcharts inside subgraphs when it fits without adding crossings or legend entries.
- Keep more transition labels beside their paths in composite states and across flowchart subgraphs.
- Reduce crossings between parallel class relationships and return paths. Reuse columns for disjoint paths and place labels on long horizontal lines.

### Bug fixes

- CLI input loading now streams incrementally up to `max_input_bytes + 1` instead of pre-allocating the full configured byte budget, preventing memory amplification and integer overflow panics on large `--max-input-bytes` overrides.
- Collapsed flowchart subgraphs now deduplicate aggregated edge labels by `" / "`-delimited segments instead of raw substring matching, preserving labels that occur as substrings of another label.
- Cross-subgraph flowchart routing no longer attempts shared fan-out ports on edges with tail markers, avoiding wasted candidate retries and unintended layout fallback on unrelated subgraphs.
- Vertical bus flowchart layouts now reserve extra width only for actual inline edge labels instead of unconditionally padding by 24 columns, avoiding premature `max_cells` fallback on unlabeled diagrams.
- Parsers now reject whitespace-only class notes and zero-width-only identifiers, titles, notes, and labels instead of emitting empty lines, empty boxes, or dangling legends.
- Node-API option objects now treat explicit `undefined` values for recognized optional keys as omitted, matching the TypeScript declarations.

## [0.1.1]

Neovim plugins can now download just the LuaJIT module. Windows x86-64 joins macOS and Linux (glibc) as a supported target for this module. No LuaRocks, compiler or separate Lua installation is required.

- Download `meruni-luajit-<tag>-<target>.so` on macOS or Linux, or `meruni-luajit-<tag>-x86_64-windows-gnu.dll` on Windows. Verify the file against `SHA256SUMS.txt` before loading it. Keep `meruni-licenses.txt` with redistributed modules.
- Pass the absolute path and `luaopen_meruni_native` to `package.loadlib`, then call the returned loader. The file does not need to be renamed.
- The full archives contain the same module at `lib/meruni_native.so` or `bin/meruni_native.dll`. On Windows, Neovim supplies `lua51.dll`; `bin/meruni.dll` remains the separate C library.

The rendering API, C ABI and CLI JSON protocol are unchanged. Node-API and standalone Lua 5.4 modules remain available on macOS and Linux only.

## [0.1.0]

Meruni lays out Mermaid diagrams on a Unicode character grid. Use the Zig module in a renderer, load a native library in an editor or terminal, or pipe a diagram to the CLI. Rendering runs offline without a browser.

### First release

- Render flowcharts, sequence, state, class and entity relationship diagrams, mind maps, timelines, Git graphs, pie charts, Gantt charts and XY charts.
- Parse once and lay out the same diagram at different widths and heights. Measure the result before drawing, follow a connection or map a cell back to the original UTF-8 source.
- Read text, roles, styles, links and diagnostics from a frame. The CLI also emits ANSI and version 2 JSON.
- Bound input, memory, layout work and output. Zig and C callers can request cancellation.

### Installation

Use the source archive for Zig. For a prebuilt CLI or native library, download the archive for your OS and CPU and verify it against `SHA256SUMS.txt`. From the unpacked directory, run `bin/meruni --columns 26 fixtures/request.mmd` (Windows: `.\bin\meruni.exe`).

- Linux (glibc) and macOS, x86-64 and arm64: CLI, C ABI, Node-API, LuaJIT and Lua 5.4. Load only the module that matches your Lua interpreter.
- Windows x86-64: CLI and C ABI only.

### Limits and compatibility

Meruni supports a subset of Mermaid syntax. It reports `no_fit` if the viewport is too small and `layout_unsupported` if it cannot preserve the connections and labels. Keep the source available as a fallback.

The 0.x API and ABI may change. Pin a release, use its headers and native modules together, and check `protocol_version` before consuming CLI JSON.
