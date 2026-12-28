# Meruni character grid layout core

[Host integration](host-integration.md) · [Public Zig API](../src/meruni.zig) · [C header](../include/meruni.h) · [Native object types](../examples/meruni-native.d.cts) · [Syntax coverage](syntax-parity.md)

Meruni takes Mermaid source and available space and returns a queryable character grid layout. An editor can parse once when opening a document, recompute only layout on resize, recolor on theme changes, and locate source when a user clicks an edge. The parsed diagram remains usable after the editor closes the source buffer.

All eleven diagram types share the same parse, layout, and render pipeline. Zig, C, Lua, Node, and the CLI migrated together. The old and new ABIs are incompatible. Update headers, libraries, and callers together. Only offline acceptance tests convert old snapshots.

[API and ownership](#host-api) · [Data model](#from-source-to-frame) · [Layout selection](#layout-selection) · [Failures](#failures-and-resource-limits) · [Binding conventions](#binding-conventions) · [Implementation](#implementation) · [Release criteria](#release-criteria)

## Responsibilities

| Core | Host |
| --- | --- |
| Parsing, semantic validation, source locations, structured diagnostics | Extract Markdown blocks and map local offsets to document positions |
| Grapheme widths, size constraints, layout, routing, character and style ownership | Measure the viewport, scroll, zoom, cache, and refresh |
| Queries for elements, visible regions, paths, and hits | Select, highlight, navigate, collapse, and show source on failure |
| Resource limits, cooperative cancellation, deterministic output | Schedule threads, set limits, and decide whether to retry with different constraints |

Reparse after source edits. Never reuse element IDs across versions. The core reads no terminal state, clocks, or environment variables. It has no network access or external runtime dependencies. The CLI is an ordinary caller with no special layout rules.

## Host API

This pseudocode shows how the Zig calls relate. Actual success values are opaque `*Diagram`, `*Layout`, or `*Frame` pointers.

```text
parse(run, source)                 → Outcome<Diagram>
diagram.layout(run, viewport)      → Outcome<Layout>
layout.render(run)                 → Outcome<Frame>

render(run, source, viewport)      = parse → diagram.layout → layout.render
diagram.render(run, viewport)      = diagram.layout → layout.render
```

`Outcome<T>` is either `ok(T)` or `err(Failure)`. Convenience calls release intermediate handles on success and failure. They use the same implementation and return the same content and diagnostics as staged calls. There is no separate estimator. `layout.size()` gives exact dimensions before the host decides whether to render.

```text
document = parse(run, source)                         // Release source after success.
wide     = document.layout(run, { columns: 120 })
small    = document.layout(run, { columns: 40, rows: 35 })

small.size()                                          // Size the floating window.
small.hitTest({ x, y })                               // Find elements at this cell.
frame    = small.render(run)                          // No routing or wrapping.
colored  = ansi.format(allocator, frame, options)      // Format the existing frame only.
```

The example omits `Outcome` handling and cleanup. `Run` supplies the allocator, per-stage resource limits, and optional cancellation flag for one call. `Viewport` contains only `columns` and `rows`. Each is an optional upper bound. Omission means unbounded. Zero means no space. Node and Lua require integer dimensions and budgets from 0 through `2³²−1` and reject unknown options. Zig and C use `usize` and `size_t` respectively.

### Ownership and concurrency

| Object | Owned data | When to release |
| --- | --- | --- |
| `Diagram` | Original UTF-8 input, semantic model, element table, style definitions, parse diagnostics | Release your reference when done. Each live `Layout` retains a strong reference. |
| `Layout` | Final dimensions, positioned text and graphics, paths, hit ownership, strong diagram reference | Release after the last query or render. This releases its `Diagram` reference. |
| `Frame` | UTF-8 lines, spans, used styles and links, complete diagnostics | Release when done. It borrows nothing from the input, `Diagram`, or `Layout`. |

`Diagram` checks the input length before copying the source. Lua strings, temporary Node buffers, and C pointers need only survive the call. A strong reference lets `Layout` reuse declarations, text, and source ranges without copying the model for each width. A cached `Frame` owns its display data without retaining the semantic tree or layout.

- Each successful handle gives the caller one ownership reference. Query slices and iterators live only as long as their owner. Copying a pointer does not retain it. Never release the last reference needed by an operation still in progress.
- Keep the Zig allocator backend alive until its objects are actually destroyed. In particular, do not reset a diagram’s arena after releasing the external reference while a layout still lives. Cross-thread release requires a backend that supports it.
- Published objects are read-only except for atomic reference counts. They never populate caches lazily. Threads with separate scratch space can lay out the same `Diagram` concurrently or read the same `Layout` concurrently. Host VM objects still follow their own threading rules.
- Candidate occupancy grids and routing queues expire at the end of layout. Failure destroys unpublished objects from that stage. Results must not reference temporary allocators, cancellation flags, or previous call state.

## From source to frame

```text
UTF-8 ──parse and bind──▶ Diagram ──measure and arrange──▶ Layout ──rasterize──▶ Frame
                            │                                │                    │
                   Elements and ranges                Size, paths, hits     Text and styles
```

Module dependencies enforce stage boundaries. Public entry points dispatch by diagram type and manage intermediate handles. Parsers depend on the scanner and semantic types, never the viewport. Layout engines read the semantic model, write a shared drawing plan, and call graph algorithms as needed. The rasterizer depends only on the plan and grapheme rules, never a diagram type. Formatters read `Frame` without calling back into the core.

### Parsing identifies content

The scanner records original byte positions before handling front matter, newlines, semicolons, comments, escapes, entities, and multiline labels. Each parser handles its grammar, resolves scopes, binds endpoints, and validates styles and links before returning. The semantic model excludes coordinates, wrapped lines, ports, rendered subgraphs, and mutable style match flags.

`Diagram` uses a tagged union by diagram type. Class members, sequence activations, and Gantt dependencies can have distinct types. Only element identities and origins exposed to hosts share a representation. Not every diagram reduces to nodes and edges.

- An `Id` is unique within one `Diagram` and follows source and expansion order. It survives width changes, direction transforms, and internal sorting. Display text, user names, and layout array indices cannot substitute for it.
- A `Range` is a zero-based half-open UTF-8 byte interval `[start, end)` in the original input. BOM and CRLF bytes count toward offsets. Decoding, joining, and wrapping never recompute offsets. Elements can have multiple declaration, reference, and label ranges. Synthetic elements record their origins, leaving the set empty only if none exist.
- `diagram.elements()` lists type, identity, scope, and origins. Relationships also expose endpoint IDs, markers, and multiplicities in declaration order, not screen order. `diagram.elementsAt(byte)` returns every element at that byte. Expansion permits one-to-many mappings and repeated references permit many-to-one mappings.

Member and attached note ranges belong to their node. Groups, standalone notes, titles, Git branches, Gantt tasks, explicit axes, and data series have separate identities. Selectors such as `style`, `class`, and `click` count as references to targets. Ranges sort by original byte position and may nest. Rewritten statements such as accessibility descriptions retain original ranges rather than inferring offsets from transformed text.

For example, `A & B --> C & D` expands to `A→C`, `A→D`, `B→C`, and `B→D`. The edges share an operator location but have distinct endpoint references and expansion indices. `linkStyle 1` binds only the second edge. Placing D before C cannot change styling or source navigation.

### Layout assigns cells to elements

`Layout` holds an immutable row-ordered drawing plan. Adjacent cells with identical strokes, roles, style references, and element sets can share an instruction. Each instruction records the end column, structural stroke or text, element set, and any required path start marker. The plan also records the capacity needed for line text and spans.

Structural strokes distinguish crossings, bends, gates, and plain text in the candidate grid. A literal `╪` in a label is not a crossing. After selection, `Plan.freeze` copies text and sorted ownership sets and releases the grid. `segments` traverses edges by stroke direction, edge identity, and endpoint position without parsing UTF-8 output or rerouting. Both self-loop ports touch the same node, so the solver also marks the declared start.

When composing children, the parent applies translation, reflection, trimming, and title offsets consistently. Notes, legends, titles, and accessibility descriptions count toward final dimensions. Rendering and queries share transformed coordinates. Output cannot add a title row or remove a blank column afterward.

| Query | Meaning |
| --- | --- |
| `layout.size()` | Final `width × height` in cells, without allocation or a new layout |
| `layout.element(id)` | Origins, visibility, and zero or more regions. Routed elements also expose ordered segments, endpoints, and label regions. Unknown IDs differ from known invisible elements. |
| `layout.hitTest(point)` | Returns `Hits` with `ids` in ascending ID order and the cell’s display `role`. Blank space outside elements and out-of-bounds points return an empty set. The host can retrieve origins through `Layout` without keeping the original `Diagram` handle. |

In Zig, `layout.element(id)` returns an optional `Placement`. Its `visibility` is `visible`, `collapsed`, or `hidden`. `regions.next()` yields rectangles with roles. For relationships, `segments.next()` yields orthogonal segments in declaration direction including both endpoint cells. A single-cell path has identical `from` and `to`. Inline labels do not interrupt paths. Legend samples are not path segments. Node and Lua convert iterator results to arrays.

Coordinates start at the top left and increase rightward and downward. Rectangles use half-open intervals. Hits follow actual occupancy and explicit node regions, never edge bounding boxes. Both cells of a wide grapheme hit the same element. Parent frames cannot take child links. A crossing returns both owners without allowing turns or inheriting either link. Shared trunks record all participating edges and allowed connections. Explicitly collapsed members keep their identities and queries can locate their representative.

### Rasterization produces display data

`Plan.rasterize` writes strokes and text row by row and merges spans by role and style. It never routes, shrinks the canvas, or wraps text. Given sufficient resources, every valid `Layout` must render. Out-of-bounds writes or unresolved conflicts are internal errors. Retrying another layout would hide the defect.

Each `Frame` line stores UTF-8 text once. Spans reference byte ranges in that line and carry a role and optional style reference. Ordered spans cover the text without gaps or splits inside grapheme clusters. Unused trailing spaces may be implicit. The style table holds validated classes, properties, and links. There are exactly `height` lines, each at most `width` cells wide. Geometry queries stay on `Layout` so hosts need not copy a complete hit table.

Plain text, ANSI, JSON, and native objects all derive from this data. Theme changes require only a `Frame`. Only the ANSI formatter generates controlled SGR sequences. It must never append user control bytes or automatically open links.

## Layout selection

### Enforce constraints before comparing quality

1. Try natural layouts in a fixed order. If one fits the viewport and budget, more space must not change the output.
2. If space is tight, try diagram-specific spacing, port moves, track adjustments, semantic wrapping, and combinations of independent regions. Never implicitly reverse declared direction, collapse subgraphs, truncate with ellipses, or drop relationships.
3. Check final dimensions, grapheme occupancy, text and style ownership, endpoints, direction, connectivity, and duplicate connections for every candidate. Lossy representations require explicit syntax support and a diagnostic. Smaller area cannot rescue an invalid candidate.
4. Within a compression level, compare quality by diagram type. Break ties by source order and candidate generation order, never hash traversal, thread completion, or wall time. Stop early only when a deterministic optimum condition holds.

Both width and height guide generation. Two independent `5×3` layouts with a one-cell gap fit vertically in `5×7` or horizontally in `11×3` but cannot fit in `5×3`. Checking rows only after stacking would incorrectly reject the second viewport.

Diagram types compare crossings, bends, path lengths, wraps, and dimensions as needed rather than using a universal weighted score. Class diagrams compare crossings, inheritance or ownership detours, bends, length, then area. Sequence diagrams preserve message order and lifeline ownership before minimizing wraps and whitespace.

### Unequal branches and edge labels

In an acyclic flowchart, Meruni tries to align the last nodes of unequal branches immediately before their join. It moves only nodes with one incoming and one outgoing edge, working back from the join. Roots, forks and joins keep their original layers.

The [lane planner](../src/flow_lanes.zig) routes edges that skip layers along the outside of the diagram. Edges with only one accessible side choose first. Branches from the same fork can nest on one side. Disjoint turns can share a row or column. The guides never become nodes: each edge keeps its identity, endpoints and label ownership.

- In a vertical flowchart, a long edge reserves label space beside one intervening layer. A label between adjacent layers can wrap beside either port. Only that gap grows if the label needs more rows.
- In a horizontal flowchart, one caption can span several layers. Meruni measures the full straight section between turns and adds any missing columns to one gap.

If a guided layout needs a crossing, a reversal, a detached label or more space than available, Meruni retries with the general router. A leaf subgraph with no member connections across its boundary can use the same layout as a standalone graph. Meruni reserves space for the enclosing borders and keeps the frame router's layout if it avoids extra crossings or legend entries.

For paths that cross state or subgraph boundaries, the [frame router](../src/cross.zig) tries unused space beside an arrow or a vertical line before adding a legend entry. If a label still needs a legend, the router can try separate ports for labeled branches. It keeps the alternative only if it fits, avoids crossings and needs fewer legend entries.

### Class relationships on one side

When the layered class layout cannot separate parallel relationships, [the rail layout](../src/relations.zig) draws the connections along one side of the boxes. It swaps neighboring boxes only when that removes more crossings than it introduces. Parallel paths use opposite port orders at their two ends so the shorter paths nest inside the longer ones.

Disjoint vertical paths can use the same column. A horizontal path can carry its own label if the text and its padding fit between the bends without covering a crossing. Otherwise the label stays at the end of the row.

### What each diagram retains

| Diagram | Fixed at parse time | Recomputed for each layout |
| --- | --- | --- |
| Class, ER | Members or attributes, scopes, endpoint markers and multiplicities | Wrapping inside boxes, layers, ports, self-loops, back edges, cross-layer tracks, group composition |
| Flowchart, state | Edge expansion order, nested scopes, directions, state regions, explicit collapse requests | Shared trunks or separate channels, frame gates, parallel region arrangement, labels, legends |
| Sequence | Participants, messages, activations, creation and destruction, control fragments | Lifeline spacing, message rows, note coverage, fragment borders |
| Mind map, timeline | Indentation tree or event order by section | Branch indentation, period column width, event wrapping |
| Git graph | Branch history, parent commits, merges, cherry-picks | Track order, direction transforms, label positions |
| Gantt, XY, pie | Dependencies and dates, numeric series, or proportions | Axes, ticks, scale, fractional glyphs, bar lengths, description positions |

## Failures and resource limits

`Failure` requires no allocation to return. It holds a stage, machine-readable reason, optional source range, and reason-specific numbers. Messages derive from reasons. Hosts should not parse them. Fatal parse errors stop processing without publishing a partial model. Successful objects carry applicable diagnostics in parse then layout order, ordered by origin and creation within each stage. All current notices arise during parsing and binding and remain available on layouts and frames. Rejected candidates cannot leak warnings and repeated rendering cannot accumulate them.

| Condition | Result and handling |
| --- | --- |
| Invalid argument, invalid UTF-8, prohibited control, unsafe link | `invalid_argument`, `invalid_utf8`, `unsafe_text`, `unsafe_link` respectively. Check original text and decoded entities, escapes, and links. Never execute callbacks. |
| Syntax error, recognized but unsupported construct, unbound reference | `invalid_syntax`, `unsupported_syntax`, `unresolved_reference` respectively. Never guess a location. |
| Viewport constraint | `no_fit` with the constrained axis and supplied bound. A candidate width is not a global minimum. |
| Required connectivity or ownership cannot be preserved | `layout_unsupported`, not a partial diagram or syntax error |
| Resource limit, cancellation, allocation failure | `limit_exceeded`, `cancelled`, `out_of_memory` respectively. Limit errors identify `resource` and include `maximum` when known. |
| Inconsistent internal geometry | `internal_error`. Withhold the result and keep a minimal reproduction as a regression test. |

For example, `flowchart LR\nA -->` (one LF for `\n` and no trailing newline) lacks a target node. The parser returns `stage: parse`, `code: invalid_syntax`, `expected: endpoint`, and `range: [18, 18)`. An empty range marks an insertion point. It differs from a null location.

Each stage gets a budget. Parsing limits input, nesting, expanded elements, and storage. Layout limits candidates, canvas cells, cumulative routing work, and peak memory. Rasterization limits buffers and output bytes. `max_bytes` bounds live allocations in one stage, excluding objects retained by other stages, ANSI, and host values. `max_output_bytes` counts only UTF-8 line text, not separators. `memory()` reports stage `peak` and current `retained` bytes. `max_cells` counts neither rows nor bytes. [Limits](../src/common.zig) defines defaults. `max_scopes` counts explicit child scopes in flowcharts, state, class, and ER diagrams, excluding the implicit root. `max_candidates` limits layout attempts and `max_search_steps` limits routing queue removals.

All subgraphs, candidates, and retries in one layout share work counters. Freeing scratch memory does not refund search steps. A candidate exceeding the cell limit may be skipped for a smaller one. If no valid result exists, report a resource limit first if it blocked search. Otherwise report `no_fit` only with explicit evidence of size rejection and `layout_unsupported` in other cases. Cancellation and actual allocation failures always stop the call.

Cancellation polls only a caller-provided flag at stage boundaries, candidate changes, and bounded intervals in long loops. It neither calls the host nor guarantees a wall-clock timeout. Zig uses the atomic flag referenced by `Run.cancel`. In C, create it with `meruni_cancel_create`. After `meruni_cancel_request`, wait for associated calls to return before releasing it. Synchronous Node and Lua APIs accept resource budgets but expose no cancellation flag. Each call starts fresh counters. Failure does not affect later calls on the same diagram.

## Binding conventions

| Interface | Contract |
| --- | --- |
| Zig | Exposes the objects, queries, value types, and formatters described above. Callers need not know the internal arena structure. |
| C | Opaque handles and length-bearing inputs and read-only slices. Constructors return status and write a handle or fixed-size failure details. Failure clears the handle. Initialize options for defaults and use presence bits to distinguish zero from omission. Release each acquired reference once. Access lines, spans, and geometry directly without JSON. |
| Node, LuaJIT, Lua 5.4 | Native `Diagram` and `Layout` objects, host values for `Frame`. Explicit `close()` is idempotent. Finalizers release only open references. Access after closing returns an explicit error. The Lua builds and load paths stay separate. |
| CLI | Uses the shared convenience call and formats text, ANSI, or protocol v2 JSON. `protocol_version` belongs to serialization, not `Frame`. |

C callers can use `meruni_parse`, `meruni_layout_create`, and `meruni_frame_create` in stages or obtain frames directly with `meruni_render` and `meruni_diagram_render`. Zero-initialize `meruni_cursor` and `meruni_path_cursor` and iterate each element separately. Node and Lua share semantics and conversion rules. Host adapters handle argument types, handle lifetimes, and data transfer. Coordinates, element numbers, and source offsets start at zero everywhere. Lua sequence indices follow Lua conventions. Compare field meanings across interfaces, not JSON key order or localized messages.

In JSON, Node, and Lua, each `frame.lines` entry contains `text` and `spans`. A span is `[start, end, role, style?]` where `style` indexes `frame.styles`. Slice by UTF-8 bytes with `Buffer.from(line.text).toString('utf8', start, end)` in Node or `line.text:sub(start + 1, end)` in Lua. Zig’s `Span` and C’s `meruni_span` use named fields.

## Implementation

| Modules | Responsibilities |
| --- | --- |
| [Objects and entry points](../src/core.zig), [call parameters](../src/run.zig) | Handle lifetimes, stage budgets, allocators, failure classification |
| [Document](../src/document.zig), [source index](../src/source.zig) | Scan and dispatch, bind selectors, merge forward references, collect and sort origins |
| [Shared types](../src/common.zig), [grapheme width](../src/width.zig) | Separate parse context from layout workspace and use identical grapheme boundaries for measurement and placement |
| [Relationships](../src/relations.zig), [class layout](../src/class_layout.zig), [independent panels](../src/panels.zig) | Generate boxes, wrapping, and ports from read-only declarations and combine independent regions according to available dimensions |
| [Routing](../src/route.zig), [paths](../src/paths.zig), [cross-frame layout](../src/cross.zig) | Layering, ordering, relaxation, track scheduling, cross-frame ports, shared trunks |
| [Structural strokes](../src/stroke.zig), [drawing plan](../src/plan.zig), [ANSI](../src/ansi.zig) | Freeze the selected candidate, query geometry and hits, generate frames, and format on demand |

## Release criteria

### Required behavior

- **Parse once, lay out repeatedly.** For each type, run `120 columns → 40 columns → 1 row → minimal budget → 80 columns → 120 columns`. Compare each step with a single call using identical options. First and last results must match exactly. Count operations separately to verify one parse and no new layout for `size()`, hits, rendering, or recoloring.
- **Independent lifetimes.** Overwrite the input after parsing. Query and render after releasing the external `Diagram`. Read and color the `Frame` after destroying the `Layout`. Compare concurrent and serial layouts, interleave releases, and check leaks, dangling references, and double releases by host finalizers.
- **Correct dimensions.** Test natural size, exact fit, one less on either axis, simultaneous constraints, and zero space. Shrinking may trigger reflow or explicit failure, never overflow. Check horizontal and vertical composition changes, title offsets, trimming, wide graphemes, and combining characters.
- **Semantic fidelity.** Independently trace final output against input endpoints rather than relying on layout self-checks. Deliberately breaking a path, swapping links on same-name nodes, or exchanging endpoint multiplicities must fail checks. Cover four directions, parallel edges, self-loops, back edges, frame crossings, shared trunks, and collapse.
- **Source mapping.** Cover BOM, CRLF, multiline Markdown, entities, identical names in distinct scopes, multiple endpoint expansion, and implicit declarations. Check source to element, element to region, and hit to source. Wrapping must preserve origins.
- **Recovery.** Inject allocation failures in parsing, layout, rendering, and binding construction. Test exact and one-unit-short budgets, cancellation, oversized labels, deep nesting, invalid bytes, and random input. No crashes, hangs, partial diagrams, or diagnostics from previous candidates.
- **Consistent interfaces.** Compare the same successes and failures across Zig, C, Node, both Lua builds, and the CLI. Check frames, roles, styles, links, diagnostic ranges, and budget fields. For interfaces exposing `Layout`, also compare geometry and hits. Run supported builds and hosts on each platform. Skips and cross-builds are not runtime passes.

### Quality baseline

These [complex cases](../fixtures/eval/manifest.json) predate the refactor and include the earlier class diagram optimizations. Compare each input individually, not just total successes. Count crossings and bends only in final edge spans, excluding borders and text.

| Examples and constraints | Before refactor | Release requirement |
| --- | --- | --- |
| All complex cases at natural width, 120, 80, 60, and 40 columns | 21, 21, 19, 13, and 10 successes respectively | No previously rendered input may fail. New successes must pass semantic checks. |
| [Compiler classes](../fixtures/eval/class-compiler-ir.mmd) at natural width and 40 columns | `69×33` and `39×35`, no crossings or bends | Preserve direct links, complete generics, styles, and notes at both widths. Fit a `40×35` viewport. |
| [Plugin classes](../fixtures/eval/class-plugin-architecture-lr.mmd) at natural width and 72 columns | `78×11` and `72×11`, no crossings and four bends each | Preserve separate back edges, self-loops, bidirectional markers, and multiplicities without adding crossings or bends. |

Keep the [layout measurement](../scripts/measure-layout.mjs) stability checks. Equal-width renames must not move unrelated nodes. For wider names, compare moved node counts and maximum displacement per case. Retain independent criteria from [topology](../tests/topology.zig) and [semantic tests](../tests/semantics.zig). Report protocol and visual differences separately. Update snapshots and previews separately only after review and approval.

### Performance and final checks

Alternate baseline and candidate on the same machine with identical optimization levels and inputs. Use the [Zig](../bench.zig) and [Node](../scripts/bench-node.mjs) benchmarks to measure single calls, parsing alone, layout with model reuse, rendering existing layouts, host conversion, and release. Record median times, peak temporary memory, and retained bytes by handle type. Verify correct results first. Fast failures are not speedups.

For this refactor, investigate before release if a case’s median single-render time exceeds baseline by more than `max(1 µs, 10% of baseline)` for three consecutive rounds. Compare resize batches with reparsing each time and report parses saved and elapsed time. Live allocations after cleanup must not grow with iteration count. See [Acceptance tests](acceptance.md#performance) for local measurements and unverified items.

Run the [repository acceptance procedure](acceptance.md). Also check header and library symbols, TypeScript declarations against native objects, both Lua module paths, and packaged examples. Record untested platforms, skips, all reviewed differences, and unresolved limitations. To roll back, restore the previous artifacts together. Never mix ABI generations.
