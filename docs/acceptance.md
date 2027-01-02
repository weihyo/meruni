# Meruni acceptance tests

## Platform coverage

This table records [v0.1.0 CI](https://github.com/weihyo/meruni/actions/runs/49737305647) and [release verification](https://github.com/weihyo/meruni/actions/runs/49740025190). Cross-compilation does not count as a runtime test on the target.

| Platform | Checks run |
| --- | --- |
| macOS arm64 | CI tested all interfaces. Local ReleaseSafe tests on an Apple M5 Pro ran the CLI, C ABI, Node.js 24 and 26, Neovim 0.13 / LuaJIT, and Lua 5.4.8, including runs from the extracted release candidate. |
| Linux x86-64 | CI tested all interfaces, layout, gallery, strict TypeScript types, and CLI and native examples from the extracted archive. |
| Windows x86-64 | CI ran Zig tests, CLI success and failure cases, and a C program that loads the DLL, queries frames, and checks budgets. The CLI and C example also ran after extraction. |
| Linux arm64, macOS x86-64 | Local ReleaseSafe cross-builds and archive inspections only. No runs on the target systems. |

Local tests built Lua 5.4.8 from source with the [C runner](../examples/embed-lua54.c), without reusing the LuaJIT module. A separate Zig project imported the candidate source package locally. Output matched the pinned snapshots at both 27 and 26 columns.

Since v0.1.1, Windows CI must also load the source-built LuaJIT module in official Neovim and compare CLI, C ABI, and LuaJIT results in [tests/native.lua](../tests/native.lua). The release rehearsal separately loads the standalone asset. DLL import table inspection cannot replace either runtime test.

## Release rehearsal

[Packaging PRs](../.github/workflows/release-rehearsal.yml) rehearse the five-target build on Linux with read-only permissions. They verify the downloaded manifest, revision, version and checksums. Manual and tagged release runs also exercise the downloaded archives on macOS and Windows.

Run from the repository root on macOS or Linux. The release workflow schedules one Linux build for the whole distribution. Use these tasks to rehearse it locally. The build replaces `zig-out/release-build` and the packaging step reads these binaries without rebuilding them.

```sh
mise install --locked
export RELEASE_PLAN="$(mktemp)" RELEASE_DIR="$(mktemp -d)" RELEASE_VERSION=rehearsal
mise run release:plan
mise run build:release
mise run release:package
mise run release:verify
```

For a standalone rehearsal, the native commands below use Zig and the Python standard library to package the distribution. Use an empty output directory to exclude stale artifacts.

```sh
./scripts/check-zig-package.sh
dist=$(mktemp -d)
python3 scripts/package-release.py --output "$dist"
./scripts/check-release.sh "$dist"
```

- The [Zig integration check](../scripts/check-zig-package.sh) creates a source archive with `git archive HEAD` and runs `zig fetch` and the [example](../examples/zig/main.zig) in a temporary project. It tests the committed package manifest, not uncommitted library changes.
- The [packaging script](../scripts/package-release.py) cross-builds five targets from the working tree. It produces four tar.gz archives, one ZIP, and five standalone LuaJIT modules extracted from those archives. `meruni-licenses.txt` combines licenses and notices for the modules. `SHA256SUMS.txt` records asset hashes. `RELEASE.md` contains the release notes. The version comes from [build.zig.zon](../build.zig.zon) and the notes from the matching section of [CHANGELOG.md](../CHANGELOG.md). Pass `--tag vX.Y.Z` to check the intended tag before building.
- The [artifact check](../scripts/check-release.sh) verifies checksums, extracts the host archive, and runs the CLI and C example. It requires Neovim with LuaJIT. After comparing the bundled and standalone modules byte for byte, it loads each by path in a separate process and compares the [same example](../examples/demo.lua) against the pinned TSV. Unix also requires Node.js 24+. Set `LUA54` to a command name or absolute path to test standalone Lua 5.4. These runs say nothing about other architectures.
- After merging the release commit, manually trigger [Release](../.github/workflows/release.yml) in GitHub Actions. Manual runs rehearse without publishing. Check [CI](../.github/workflows/ci.yml), extracted package runs on all three systems, and the files and notes in the `distribution/` directory of `release-dist`. CI downloads the same artifact ID on each host and checks the manifest digest, revision, version and file contents before running the examples. To publish, separately push a tag matching the package version and still pointing to the built commit. If upload stops, inspect existing drafts and assets first. Never overwrite a published version.

## Local checks

Run from the project root. Scripts read checked-in expectations without regenerating baselines. If standalone Lua 5.4 is missing, its check is skipped. Set `LUA54=/path/to/lua5.4` to require it.

```sh
mise install --locked
mise run verify
mise run check:files
```

[Project tasks](../mise.toml) use the same `check` and `test` entry points locally and in CI. `verify` runs them in that order. Linux also checks the gallery without writing files, installs temporary TypeScript dependencies through npm, imports the committed Zig package, tests the release scripts, and measures layout and stability. The Linux CI `setup` task requires standalone Lua 5.4. On Windows the native suite exercises the CLI, C DLL and Neovim. Run `mise run check:files` separately for the repository hooks.

Run `mise tasks` to see all commands. To run just the unit tests, use `mise run test:unit` or the native `zig build test`. `mise run build` defaults to ReleaseSafe. Set `OPTIMIZE` to `debug`, `fast` or `small` to try another mode. Use `mise run bench`, `mise run bench:node` and `mise run measure` for the benchmarks and layout measurements.

- The suite runs [Zig tests](../test.zig), [binding argument tests](../bindings/bridge.zig) and [metadata comparison tests](../scripts/metadata-diff.test.mjs). [Core object tests](../tests/core.zig) cover repeated layout for eleven types, independent release, concurrent reads, retries, budgets, cancellation, and allocation failures.
- [CLI tests](../tests/cli.mjs) read 142 pinned JSON files: 69 diagrams at 120 and 1 columns, plus the single request at 1, 26, 27, and 120. They compare protocol v2 frames with native Node results, then use [offline conversion](../scripts/observations.mjs) to check legacy text, roles, styles, links, and warnings. One column below natural width, 26 diagrams reflow and the rest explicitly fail. Tests also check exit status, stdout, stderr, 10 reference snapshots, and 146 syntax records.
- [Geometry tests](../tests/geometry.mjs) check regular and complex cases at natural width, 40, 72, 80, and 120 columns, and exact viewports. They also cover self-loop direction, duplicate names across frames, shared trunks, collapse, and hidden relationships. They check visible paths for endpoint adjacency, per-cell hits, and continuity. The [complex diagram suite](../scripts/eval-complex.mjs) checks layout invariants.
- The [C example](../examples/demo.c) compiles and links against the installed header and shared library. [Neovim / LuaJIT](../tests/native.lua) reads FFI declarations from that header and compares structured Lua and C results with the CLI field by field. All 142 matched. The run also checked 36 C exports. [Standalone Lua 5.4](../examples/demo.lua) and LuaJIT example output passed the [pinned TSV](../fixtures/lua-parity.tsv) and snapshot checks.
- The [TypeScript example](../examples/demo.cts) ran on both Node major versions. A separate `tsc --strict --noEmit` run checked the [declarations](../examples/meruni-native.d.cts) and example. Runtime type stripping does not replace static checks.
- The [gallery script](../scripts/build-gallery.py) builds the [Markdown gallery](gallery.md) and [HTML preview](../preview.html) from reviewed snapshots. Acceptance tests never refresh reference data or rewrite `fixtures/`.

### Comparing old and new output

The refactor baseline was `da68965` plus the class diagram optimizations then in the working tree, not the bare commit. Each of 91 regular and complex inputs ran at natural width, 1, 40, 60, 72, 80, and 120 columns, then natural width again. All 728 independent comparisons matched observable output and failure categories, not protocol field names.

A separate check used one column less than natural width. Two previously rejected diagrams now reflow: [independent class boxes](../fixtures/class-metadata-identifiers.mmd) use 23 of 25 columns and [parallel states](../fixtures/state-metadata-nested.mmd) use 28 of 37. Both checks covered text, styles, and diagnostics.

Seed 42 generated 3000 flowcharts, class diagrams, and state diagrams across four directions. Of these, 2980 succeeded and 20 flowcharts returned `layout_unsupported`, the same 20 as the pinned baseline. Checks found no gaps, reversed directions, or endpoint adjacency errors in 14838 successful relationships. This sample does not establish support for every topology.

Temporary programs forced Lua 5.4.8 allocation failures during handle creation or result conversion and Node exceptions during property assignment. Existing diagrams and layouts still rendered after 217 Lua memory errors and 256 Node exceptions. This did not simulate Node VM memory exhaustion. These cases are outside `mise run verify`.

## Connections and markers

Start with these minimal examples. Trace each path from A to the arrow at B, C, or D, then follow the back edge from C to A. Counting arrows alone misses paths with a single missing cell.

```sh
printf '%s\n' 'flowchart TD; A --> B & C & D; C --> A' | zig-out/bin/meruni
printf '%s\n' 'flowchart LR; A <--> B; A --> C' | zig-out/bin/meruni
printf '%s\n' 'flowchart LR; A --> B; A <--> C' | zig-out/bin/meruni
```

[Topology tests](../tests/topology.zig) trace the final frame, continuing straight through `╪`. They deliberately delete a cell to verify gap detection. Across 36 complete bipartite graphs from 4×4 to 12×12 in four directions, each of 2544 endpoint pairs must appear exactly once. Tests also cover 128 directed acyclic graphs, narrow track reuse, frame gates, and independent chains with mixed directions.

This independent review predates the refactor. It reran the same inputs after changes against baseline `9305305`. These experimental results are separate from the current verification suite.

| Input set | Inputs | Successful after changes | Issues before → after |
| --- | ---: | ---: | --- |
| Four-node directed graphs, four directions, no self-loops | 16384 | 14522 | Success with missing connections: 88 → 0 |
| Five-node DAGs, four directions, fixed topological order | 4096 | 4071 | Missing connections: 0 → 0 |
| Four-node graphs with unique short edge labels | 10040 | 9714 | Incomplete labels: 12 → 0 |
| Two to five branches with varying start markers | 5440 | 5440 | Identical output for different markers: 24 groups → 0 |

Success counts did not fall. Among four-node graphs, 1862 inputs still returned `layout_unsupported`. The connectivity check allows turns at `┼` and cannot rule out every false connection. These results do not cover every combination of line styles, self-loops, parallel edges, and frame crossings.

## Examples by width

All 70 regular examples rendered at natural width and at 70, 80, 100, and 120 columns. At 60 columns, 69 rendered. At 40, 63 rendered. The rest returned `no_fit`. Only [static animation steps](../fixtures/flow-edge-steps.mmd) produced a notice.

### Historical results for official examples

Obtain the [pinned Mermaid syntax documentation](https://github.com/mermaid-js/mermaid/tree/066bcec0ef73056b44c8a2a7d9b1d3662aee53dc/packages/docs/syntax) and pass the local `packages/docs/syntax` path to the script. It extracts only complete `mermaid-example` fences from nine documents without rewriting inputs. Without a directory it tests the repository’s 70 `.mmd` files. Keep the two datasets separate.

```sh
node scripts/measure-layout.mjs /path/to/mermaid/packages/docs/syntax
```

| Columns | Rendered / 286 | With warnings | Total cells | Crossings | Bends | Legend rows |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Natural | 285 | 5 | 114423 | 51 | 439 | 2 |
| 40 | 250 | 4 | 70995 | 35 | 366 | 2 |
| 60 | 272 | 5 | 95209 | 45 | 409 | 2 |
| 70 | 282 | 5 | 109033 | 50 | 437 | 2 |
| 80 | 285 | 5 | 114157 | 51 | 439 | 2 |
| 100 | 285 | 5 | 114237 | 51 | 439 | 2 |
| 120 | 285 | 5 | 114237 | 51 | 439 | 2 |

The 286 external examples were not rerun in this round. An earlier baseline rendered 235 at natural width and 232 at 80 columns. In the table, both widths rejected only `flowchart.md:1201`, which contains a callback. Five diagrams produced warnings: animation steps became static labels, collapsed subgraphs stayed expanded, cross-group ER relationships used group paths in titles, or mind map icons were omitted. Counts do not measure full Mermaid compatibility.

The [measurement script](../scripts/measure-layout.mjs) checks that lines and spans reconstruct each other, metadata points to valid spans, and sufficient width reproduces natural output exactly. Area sums width times rows for successes. Crossing and corner counts use only `edge` spans and exclude frame gates. Different widths admit different inputs, so smaller total area need not mean better layout.

For the 36 complete bipartite graphs above, `--stability` renames A to Z or ZZ. With Z, all 540 other nodes stay put. With ZZ, 72 move by at most one cell in Manhattan distance. This check uses only single-cell characters.

## Performance

Three rounds alternated the pinned baseline and refactored version on one machine. Tables show the median of the three round medians. A case blocks release if its per-call time exceeds baseline by more than `max(1 µs, 10% of baseline)` for three consecutive rounds. None of 19 Zig or 10 Node cases triggered this rule. Expected one-column rejections are separate from successes so failures never count as rendering speedups.

The [Zig benchmark](../bench.zig) times nine batches of at least 8 ms each and reports the median per-call average in microseconds. Each call parses, lays out, renders, and releases. It excludes file reads, process startup, JSON, and host conversion.

| Single render | Baseline | After refactor |
| --- | ---: | ---: |
| Single request | 1.446 | 1.891 |
| Sequence | 3.290 | 3.781 |
| Complex class graph | 15.532 | 14.949 |
| Plain 8×8 LR | 121.553 | 107.268 |
| Plain 8×8 TD | 118.862 | 113.288 |
| Cross-frame 8×8 LR | 150.148 | 133.761 |
| Cross-frame 8×8 LR, 80 columns | 108.396 | 108.731 |

For successive widths of 120, 40, 80, and 120 columns, one path reparses each time and the other reuses a `Diagram` parsed before timing. Including setup, reuse saves three parses across four layouts. Times are in microseconds. Isolated layout and rendering use 40 columns.

| Example | Parse only | Layout only | Render only | Four renders with reparsing | Four renders with reuse |
| --- | ---: | ---: | ---: | ---: | ---: |
| Sequence | 1.364 | 1.963 | 0.303 | 15.037 | 9.303 |
| Compiler classes | 6.962 | 20.663 | 1.013 | 107.831 | 78.861 |

`memory()` reports stage peak and bytes retained by that handle, excluding earlier objects and host conversion. For the compiler class diagram, `Diagram` retains 17930 bytes. At 40 columns, `Layout` peaks at 306184 bytes and retains 17848. The independent `Frame` retains 24746. Layouts retain a diagram reference. Count each shared diagram once in cache estimates.

The [Node benchmark](../scripts/bench-node.mjs) includes host object creation and reports the median of 11 batches after two warmups. Run `node scripts/bench-node.mjs /path/to/baseline.node` to alternate modules in one process. The script checks text, roles, and metadata before timing. These Node.js 26 measurements are in milliseconds.

| Single call | Baseline | After refactor |
| --- | ---: | ---: |
| Single request | 0.0062 | 0.0066 |
| Mixed-direction nesting | 0.0474 | 0.0464 |
| Plain 8×8 LR | 0.5770 | 0.5108 |
| Plain 8×8 TD | 0.8000 | 0.7369 |
| Cross-frame 8×8 LR | 0.8027 | 0.7114 |
| Cross-frame 8×8 LR, 80 columns | 0.6863 | 0.6095 |

Small diagrams did not consistently render faster in single calls. With parse reuse, four Node layouts fell from 0.0695 to 0.0636 ms for the sequence diagram and from 0.2605 to 0.2315 ms for the compiler class diagram. Each result still needs new host objects. Zig timings do not measure editor frame latency.

## Reference package and Unicode

Run full acceptance before the optional reference comparison. Use `mise run compare:ref` or the commands below. Set `REF_PKG` to an existing package directory to skip the download. The comparison keeps downloads and audit output in a temporary directory without replacing pinned snapshots.

```sh
ref_dir=$(mktemp -d)
npm install --prefix "$ref_dir" --ignore-scripts --no-audit lovely-mermaid@0.3.3
pkg="$ref_dir/node_modules/lovely-mermaid"
node scripts/compare-reference.mjs "$pkg"
node scripts/audit-syntax.mjs "$pkg/dist/index.js" zig-out/bin/meruni "$ref_dir/audit"
diff -u fixtures/parity/syntax-audit.tsv "$ref_dir/audit/syntax-audit.tsv"
node scripts/probe-combinations.mjs "$pkg/dist/index.js" zig-out/bin/meruni

```

The offline complex diagram check reads `fixtures/eval/lovely-0.3.3.json` directly without downloading the reference package:

```sh
node scripts/eval-complex.mjs --check
```

[Syntax coverage](syntax-parity.md) explains intentional differences. Builds embed Unicode 17.0.0 property tables without network access. To regenerate them, put the five UCD text files listed by the [generator](../src/unicode/generate.mjs) in one directory and run `node src/unicode/generate.mjs /path/to/ucd`. The [Unicode license](../src/unicode/LICENSE.txt) applies.

[Historical measurements](../fixtures/verification.txt) · [Syntax differences](../fixtures/parity/syntax-audit.tsv) · [Gallery](gallery.md) · [Complex diagram evaluation](eval-complex.md)
