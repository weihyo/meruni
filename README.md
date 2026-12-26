<h1 align="center">Meruni</h1>

<p align="center">
<a href="https://github.com/weihyo/meruni/releases"><img src="https://img.shields.io/github/v/release/weihyo/meruni" alt="Release"></a>
<a href="https://github.com/weihyo/meruni/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License"></a>
</p>

<p align="center">Zero-dependency Mermaid character-grid layout engine in Zig, with CLI, C, LuaJIT / Neovim, Lua 5.4, and Node-API bindings.</p>

Embed Meruni in an editor, terminal, Markdown renderer, or AI agent to lay out diagrams within a row and column budget and map cursor cells back to nodes, edges, or source ranges. The Zig core never queries terminal size, spawns subprocesses, or requires a browser or network connection.

For example, `flowchart LR; A[客户端] -->|请求| B[服务端]` rendered in 26 columns and 3 rows:

```text
┌────────┐ 请求 ┌────────┐
│ 客户端 ├─────▶│ 服务端 │
└────────┘      └────────┘
```

## Choosing an API

| Task | Call | Keep |
| --- | --- | --- |
| Generate a single preview | `render` | `Frame` for text, roles, styles, links, and diagnostics |
| Resize a window | `parse` once, then call `diagram.layout` with each new viewport | `Diagram` for the read-only model and original source |
| Size a floating window, hit-test, or jump to source | `layout.size`, `layout.hitTest`, `layout.element` | `Layout` for actual dimensions, regions, and paths |
| Redraw or change themes | `layout.render` to redraw, or reuse existing spans to recolor | `Layout` to redraw, just `Frame` to recolor |

The CLI and native bindings share one core. APIs and ABIs may change during `0.x`—pin a release version and use matching headers, declarations, and libraries. Check `protocol_version` before reading CLI JSON.

## Installation

Download a prebuilt archive and `SHA256SUMS.txt` from [GitHub Releases](https://github.com/weihyo/meruni/releases), verify the SHA-256 digest for the matching filename, and run the CLI from the extracted directory:

| Platform | Archive suffix | Included interfaces |
| --- | --- | --- |
| macOS | `aarch64-macos.tar.gz`, `x86_64-macos.tar.gz` | CLI, C, Node-API, LuaJIT, Lua 5.4 |
| Linux (glibc) | `x86_64-linux-gnu.tar.gz`, `aarch64-linux-gnu.tar.gz` | CLI, C, Node-API, LuaJIT, Lua 5.4 |
| Windows x86-64 | `x86_64-windows-gnu.zip` | CLI, C (DLL + import library), LuaJIT / Neovim |

```sh
./bin/meruni --columns 26 --rows 3 fixtures/request.mmd
```

For Neovim standalone LuaJIT modules, Zig/C/Node/Lua host integration, or building from source, see [Host integration](docs/host-integration.md).

## Supported diagrams

Meruni supports a subset of Mermaid syntax across eleven diagram types (see [Syntax coverage](docs/syntax-parity.md) for limitations and [Gallery](docs/gallery.md) for rendered examples):

- **Flowchart**: four directions, splits/joins, back edges, self-loops, nested subgraphs, `view: collapsed`, mixed-direction routing, multiline Markdown labels, shapes, styles, and links.
- **Sequence**: participant types and aliases, solid/dashed/async/self messages, notes, activation, numbering, control fragments, creation, and destruction.
- **State**: start/end pseudostates, composite states, parallel regions, choices/forks/joins, cross-level ports, and node styles.
- **Class & ER**: members, stereotypes, generics, namespaces, cardinalities, composite keys, cycles, and group directions.
- **Charts & trees**: Pie (`showData`, narrow wrapping), Mind map, Timeline, Git graph (`LR`/`TB`/`BT`, merges, cherry-picks, tags), Gantt (dependencies, narrow layouts), and XY chart (1/8-cell bars + line overlays).

Viewports (`columns`, `rows`) are optional; the engine compresses or rearranges layouts without truncating labels or collapsing subgraphs implicitly, returning `no_fit` or `layout_unsupported` when a constraint cannot be met. Default resource limits are 4096 input bytes and 65536 cells; see [Viewports and resource limits](docs/host-integration.md#viewports-and-resource-limits) and [Core design](docs/core-design.md#failures-and-resource-limits).

## Documentation

- **Usage & integration**: [Host integration (Zig, C, Node, Lua, Neovim & JSON)](docs/host-integration.md) · [Gallery](docs/gallery.md) · [Syntax coverage](docs/syntax-parity.md) · [Changelog](CHANGELOG.md)
- **Design & verification**: [Core design](docs/core-design.md) · [Acceptance tests & benchmarks](docs/acceptance.md) · [Color preview](preview.html)

## Acknowledgements

- Design and layout references (none used as a build or runtime dependency): [Grok CLI Mermaid renderer](https://github.com/xai-org/grok-build/blob/2bdd1d6a6369de0e8c68132ea4539e9abd9e14a8/crates/codegen/xai-grok-markdown/src/mermaid.rs), [lovely-mermaid](https://github.com/xl0/lovely-mermaid), and [OpenAI Codex `codex-mermaid`](https://github.com/openai/codex/tree/rust-v0.177.4/codex-rs/mermaid). Offline reference comparison commands live in [Acceptance tests](docs/acceptance.md#reference-package-and-unicode).
- Licensed under [MIT](LICENSE). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for reference implementation and Unicode data notices.
