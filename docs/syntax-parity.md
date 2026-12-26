# Syntax coverage and reference differences

Meruni supports a terminal-oriented subset of eleven Mermaid diagram types. Gantt and XY charts go beyond the reference package, `lovely-mermaid@0.3.3`. Check endpoints, direction, labels, and styles before comparing characters. Automated comparisons use only the reference package. Grok CLI and `codex-mermaid` inform the design. None of the three participates in building or rendering.

## Comparison results

See [Acceptance tests](acceptance.md) for commands. These samples come from different sources. Do not combine them into a single pass rate.

- [Pinned reference comparison](../scripts/compare-reference.mjs): 29 of 40 comparisons match in width, text, roles, styles, links, and warnings. Ten check each side separately for differences such as ER field comments, class namespaces and cardinalities, Git crossings and commit types, sequence arrows, and long labels. One checks identical geometry but verifies composite state frame metadata separately.
- [Synthetic syntax audit](../fixtures/parity/syntax-audit.tsv): both renderers drew 134 of 146 cases, with 76 exact matches. Only the reference drew 11 cases and only Meruni drew one. The reference ignores some errors, such as checking out a nonexistent branch. Meruni rejects these inputs. When layouts differ, matching text alone cannot establish style ownership.
- [Combination tests](../scripts/probe-combinations.mjs): all 274 cases rendered (96 flowcharts, 56 class, 98 ER, and 24 sequence diagrams). The script detected no missing key labels. Layouts need not match.

## Grok CLI and lovely-mermaid

According to [lovely-mermaid’s origin notes](https://github.com/xl0/lovely-mermaid#origin-and-credits), it began as a TypeScript port of Grok CLI’s Rust terminal renderer and then evolved independently. The pinned package does not represent current Grok CLI output.

[Grok CLI’s `mermaid.rs` at `2bdd1d6`](https://github.com/xai-org/grok-build/blob/2bdd1d6a6369de0e8c68132ea4539e9abd9e14a8/crates/codegen/xai-grok-markdown/src/mermaid.rs) handles flowcharts and state, class, ER, and sequence diagrams. It layers flowchart nodes and reduces crossings by ordering each layer by the average positions of neighbors in adjacent layers. It prefers to wrap identifiers at `_`, `-`, `.`, or `/`. Grok can truncate long labels with an ellipsis. Meruni preserves the text and returns `no_fit` if necessary.

## Comparison with codex-mermaid

The Meruni CLI at `eb084d0` and the [Rust renderer from Codex CLI 0.177.4](https://github.com/openai/codex/tree/rust-v0.177.4/codex-rs/mermaid) rendered identical inputs. The sample includes only direct `.mmd` children of [fixtures](../fixtures/) and [fixtures/eval](../fixtures/eval/) in the five shared categories: flowchart, sequence, state, class, and ER. It excludes the other six types.

| Available columns | Meruni rendered | codex-mermaid rendered |
| ---: | ---: | ---: |
| 40 | 56 / 73 | 9 / 73 |
| 80 | 70 / 73 | 16 / 73 |
| 120 | 73 / 73 | 17 / 73 |

Success means `meruni --columns N -` exited with status 0 or `codex_mermaid::render(source, N)` succeeded. These Meruni samples include nested subgraphs, composite states, and styles that Codex does not support. At 80 columns, Codex rejected 54 unsupported cases, two oversized diagrams, and one resource limit violation. Three Meruni diagrams exceeded the width. Counts do not measure routing correctness or predict compatibility with arbitrary Mermaid input.

- **Width and height**: the [single request](../fixtures/request.mmd) uses LR. Meruni places the label between boxes and needs at least 26 columns and 3 rows. Codex routes below the boxes in 22 columns and 8 rows. At 22–25 columns, this detour works better than shortening the horizontal line.
- **Routing checks**: Codex gives each edge a separate channel and distinguishes crossings from joins. Its tests enumerate directed three-node graphs in four directions. Meruni can reuse tracks for disjoint segments. Its [topology tests](../tests/topology.zig) trace directed edges, many-to-many endpoints, and paths across frames. Both verify connectivity beyond snapshot comparisons.
- **Terminal integration**: both return semantic spans for host coloring. Meruni also exposes edge labels, titles, styles, links, and warnings. [Codex Markdown previews](https://github.com/openai/codex/blob/rust-v0.177.4/codex-rs/tui/src/markdown_render/mermaid.rs) wait for the closing fence and retain highlighted source with an explanation on failure. Meruni accepts diagram source directly. The host chooses when to render and how to present errors.

## Diagram representations

These measurements predate the refactor. The external examples were not rerun for this revision. Denominators count examples in the [pinned Mermaid syntax documentation](https://github.com/mermaid-js/mermaid/tree/066bcec0ef73056b44c8a2a7d9b1d3662aee53dc/packages/docs/syntax). Natural and 80-column layouts had identical success counts. Counts include warnings and do not imply full semantic agreement with browser rendering.

| Diagram | Rendered / examples | Representation and limitations |
| --- | ---: | --- |
| Flowchart | 107 / 108 | Four directions, chains, labeled bidirectional edges, invisible alignment edges, back edges, self-loops, nesting, and mixed-direction routing across frames. Shapes map to rectangular, rounded, or decision boxes. Animation steps become static labels. Explicit `view: collapsed` replaces subgraphs with node counts and aggregates boundary edges with a warning. Callbacks are rejected. |
| Sequence | 37 / 37 | Declarations and messages identify participants by ID. Actors and role types get a separate row. `box` shows the group and members. Endpoints distinguish open, filled, asynchronous, cross, bidirectional, and circular forms. Supports `autonumber [start [step] \| off]`. Creation and destruction constrain first and last messages and the visible lifeline. |
| State | 21 / 21 | Start and end pseudostates, composite state notes, parallel regions, choices, forks, and joins. Cross-level edges connect actual members. Ambiguous names are never guessed. Narrow layouts can rearrange parallel regions without changing their internal direction. |
| Class | 33 / 33 | `Box~T~` and `Box` share a lookup key. Conflicting generic parameters are rejected. Namespace paths, stereotypes, members, and global and node notes appear as text. Adjacent layers favor direct paths. Back edges, self-loops, and longer edges can route outside. Narrow layouts tighten spacing before wrapping member declarations without splitting generics. Parallel relationships or limited outer space can require separate tracks. Multiplicities and markers follow endpoints when direction reverses. |
| ER | 25 / 25 | Quoted names with spaces, aliases, attribute comments, composite keys, textual cardinalities, and nested groups. Self-contained groups use their own directions. Direct links between members of different groups trigger a warning and path-qualified titles so they do not look like group relationships. |
| Pie | 2 / 2 | Horizontal bars show nonnegative values, including duplicate names, zero, tiny shares, and `showData`. Nonzero values occupy at least one eighth of a cell. Percentages round to integers. |
| Mind map | 12 / 12 | Preserves indentation, multiline labels, and node classes. Icons are omitted with a warning. Quoted `%%` remains part of the label. |
| Timeline | 13 / 13 | `TD` / `TB`, titles, sections, multiple events, and continuation lines. Quoted colons, semicolons, and comment markers do not split events. |
| Git graph | 35 / 35 | `LR`/`TB`/`BT`, `mainBranchName`, branch ordering, commits, checkout, merges, and cherry-picks with a parent. Normal, highlighted, and reverse commits use `●`, `◉`, and `⊗` respectively. Browser themes and curves are not reproduced. |
| Gantt | — | Not in the reference. Titles, sections, `done`/`active`/`crit`/`milestone`, dates, durations, multiple `after` dependencies, entity decoding, and narrow layouts. |
| XY chart | — | Not in the reference. `xychart`/`xychart-beta`, categorical or numeric X axis, automatic or explicit Y axis, bars at 1/8-cell resolution, and line overlays. The plot can shrink from 10 rows to 3 while retaining high, middle, and low ticks. |

The shared scanner recognizes quotes, escapes, comments, entities, and semicolons. Quoted Markdown labels can span lines. Front matter supports selected fields, not full YAML. Flowcharts, state, class, ER, Gantt, and XY diagrams accept single-line `accTitle:` and `accDescr:` and multiline `accDescr { ... }`. Widths use Unicode grapheme clusters. Terminal controls and bidirectional formatting controls are rejected.

## Styles, links, and diagnostics

Each line stores `text` once. Ordered `spans` cover it. Each span has line-relative UTF-8 byte offsets `start` and `end`, a semantic `role`, and an optional zero-based `style` index into `styles`. Styles hold class names and an optional `href`. Class definitions live in `definitions`. Frame titles and borders can have separate colors. Children do not inherit frame links. See [Frames and JSON](host-integration.md#frames-and-json) for encodings.

```mermaid
flowchart LR
  A & B --> C & D
  linkStyle 1 stroke:red
```

Edges expand in order: A→C, A→D, B→C, B→D. Index 1 selects only A→D. Call `elementsAt` on a `linkStyle` index or a `style`, `class`, or `click` target to find the relationship or node. Invisible alignment edges occupy indices but styling them produces a warning. Styles can come from `linkStyle default`, specific indices, or named edge classes. Generated class names avoid existing names. Crossings have no unique owner and inherit neither style. Invalid indices and duplicate edge IDs are rejected.

Links accept only restricted HTTP(S) URLs, root-relative paths, and fragments. The core never accesses the network or runs callbacks. The ANSI formatter emits only controlled SGR color sequences, not executable links. Sequence `links` text and URLs are validated again after JSON decoding.

For readable but lossy output, `diagnostics` explains the loss and may include original byte ranges. The text CLI sends warnings to stderr with one-based input line numbers when available. Syntax errors, dangling references, and layouts that cannot preserve connections return `invalid_syntax`, `unresolved_reference`, and `layout_unsupported` respectively, never partial diagrams.
