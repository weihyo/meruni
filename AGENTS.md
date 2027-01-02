# meruni

Meruni is a Zig layout core for Mermaid diagrams on character grids. It includes a CLI and native interfaces for C, LuaJIT / Neovim, Lua 5.4, and Node-API, with no external runtime dependencies.

## Project guide

- Requirements: `minimum_zig_version` in [build.zig.zon](build.zig.zon) sets the minimum Zig version. On supported CI platforms, `mise install --locked` installs the matching Zig toolchain, Node.js and Neovim with LuaJIT from [mise.toml](mise.toml) and [mise.lock](mise.lock). Full acceptance also requires Python 3.10+. Standalone Lua 5.4 is optional. Set `LUA54` to specify its path. File checks require the tools listed in [hk.pkl](hk.pkl).
- Code and tests: the library entry point is `src/meruni.zig`. See `src/core.zig` and [Core design](docs/core-design.md) for object lifetimes. The CLI starts in `src/main.zig`. C, Lua, and Node bindings live in `bindings/` and `include/meruni.h`. Zig tests live in `test.zig` and `tests/*.zig`. CLI and host acceptance tests live in `tests/cli.mjs` and `tests/native.lua`. See `examples/` for callers, `scripts/` for reference comparisons, audits, and gallery generation, and `fixtures/` for snapshots and test inputs.
- Local checks:
  - Check formatting without writing: `zig build fmt-check`. Format in place: `zig build fmt`.
  - Core unit tests: `zig build test`.
  - Full host verification: `mise run verify` runs read-only quality checks (`check`) followed by the platform suites (`test`). Linux also needs npm access for typechecking.
  - Repository file and format checks: `mise run check:files` (`hk check --all`). Run `hk install` to enable pre-commit hooks.
  - Benchmarks: `zig build bench`.
  - Run `mise tasks` for the [project tasks](mise.toml). Keep platform commands in mise tasks or focused scripts. Keep fixes out of `check`.
- Documentation: [Usage](README.md), [acceptance tests](docs/acceptance.md), [syntax coverage and differences](docs/syntax-parity.md), and [gallery](docs/gallery.md).

## Working rules

- Read the relevant implementation, tests, and documentation constraints before editing. Stay within the request and preserve existing changes.
- Keep each fact in the configuration, implementation, or documentation that owns it. Do not duplicate version numbers, tool arguments, or file lists. `build.zig` injects the CLI version from `build.zig.zon`.
- Run checks and fixes separately. Review diffs after formatting or hook fixes. Do not stage files automatically.
- Acceptance tests must never overwrite baseline snapshots in `fixtures/`. Update snapshots and the gallery only after approval of contract or layout changes. Use old snapshots for offline comparisons only. Do not maintain legacy protocols in the core or bindings.
- Match verification to the change. Report actual results, unverified items (such as missing Lua 5.4 hosts or platforms not run natively), and environment limits.

## Contributions

For any change intended for commit, read [contribute](.agents/skills/contribute/SKILL.md) before starting. Keep the [pinned copy](.agents/contribute.lock.json) unchanged between upgrades. Put project rules here.

- Write PRs in English.
- For documentation alone, run `hk check --all`. Otherwise run `mise run verify` and `mise run check:files` as described in [local checks](#project-guide).
- For layout or gallery inputs, run `mise run measure` and, with approval to regenerate the gallery, `python3 scripts/build-gallery.py` followed by `git diff --exit-code docs/gallery.md preview.html`. Report any pending approval. Run `mise run typecheck` for changes to `examples/meruni-native.d.cts` or `examples/demo.cts` and `./scripts/check-zig-package.sh` for Zig package exports.
- Compare the Zig API, C ABI, Node-API and Lua bindings, CLI flags, output, exit codes and JSON protocol, Mermaid syntax, layouts, diagnostics, resource limits and release archives against the latest release for [the changelog](CHANGELOG.md). Include ABI and protocol migrations. At release, move entries from `## Unreleased` to `## [X.Y.Z]` for `scripts/package-release.py`.
- Before merge, require the `CI` gate and every planned [CI](.github/workflows/ci.yml) job to pass on the latest PR head. All PRs require classification, Actions lint, Linux verification (including layout invariants, gallery sync, TypeScript typecheck and Lua 5.4) and all cross-compilation targets (including `aarch64-macos`). Only non-platform PRs classified as `fast` and pushes to `main` without changes to mise inputs or CI `full-paths` omit Stage 2 native macOS and Windows verification. Code PRs, updates to those inputs on `main`, manual runs and weekly schedules run Stage 2 after Linux succeeds. Tagged releases verify full 3-OS CI coverage via `release-verify.yml@v2` before packaging and testing the release archives on all three platforms.

## Project constraints

- **No external runtime dependencies.** Building and rendering must work offline. Embed Unicode 17.0.0 property tables directly from `src/unicode/ucd.bin`. Use `lovely-mermaid@0.3.3` only for offline reference comparisons, never as a runtime dependency.
- **Isolate Lua ABIs.** LuaJIT (`bindings/lua.zig` → `zig-out/lib/meruni_native.so` or `zig-out/bin/meruni_native.dll` on Windows) and Lua 5.4 (`bindings/lua54.zig` → `zig-out/lib/lua54/meruni_native.so`) export identical symbols with incompatible ABIs. Never mix search paths or link both into one module.
- **Platform support.** On Unix, `zig build` builds the CLI and all four shared libraries by default. Windows targets default to `-Dbindings=false` and build only the CLI and C ABI library. On Windows, run `zig build lua` separately or pass `-Dbindings=true` to include LuaJIT in the default build. Import the host’s LuaJIT through `bindings/lua51.def`. Do not bundle a Lua runtime. Never claim runtime acceptance on platforms not actually tested.
- **Safety and resources.** Never execute terminal controls or bidirectional formatting controls. Allow only the restricted safe link subset. `Limits` bounds input bytes per call and canvas cells by default. Callers must explicitly override budgets through `Run.limits`. `Viewport` constrains only columns and rows. Zero does not mean omitted.
