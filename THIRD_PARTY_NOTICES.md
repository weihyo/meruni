# Third-party notices

The terminal layouts in `src/charts.zig` and `src/gitgraph.zig`, as well as the control-fragment geometry in `src/sequence.zig`, adapt layout ideas from **lovely-mermaid 0.3.3**. The v2 flowchart shape aliases and connector glyphs in `src/flow.zig` and `src/route.zig` also follow that reference. Meruni implements its own parser, cell grid, routing, class topology and mixed-axis scope layout in Zig.

- Upstream: [xl0/lovely-mermaid](https://github.com/xl0/lovely-mermaid), [npm version 0.3.3](https://www.npmjs.com/package/lovely-mermaid/v/0.3.3)
- Upstream copyright: Copyright 2023–2026 SpaceXAI; Copyright 2026 Alexey Zaytsev.
- Upstream license: Apache License 2.0, preserved verbatim in [LICENSES/lovely-mermaid-0.3.3.txt](LICENSES/lovely-mermaid-0.3.3.txt).

The package is also an optional test oracle for diagram fixtures; it is not a Meruni runtime dependency.

## Unicode Character Database

`src/unicode/ucd.bin` contains derived Unicode 17.0.0 character properties for grapheme segmentation and terminal width. The [generator](src/unicode/generate.mjs) reads the [Unicode Character Database](https://www.unicode.org/Public/17.0.0/ucd/). See the [Unicode license and copyright notice](src/unicode/LICENSE.txt).
