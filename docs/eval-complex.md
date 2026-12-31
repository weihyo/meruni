# Complex diagram comparison (Meruni vs lovely-mermaid 0.3.3)

These 22 complex Mermaid examples cover all 11 diagram types. They compare the native Meruni renderer with the frozen offline `lovely-mermaid@0.3.3` baseline. See the [side-by-side color preview](eval-complex.html). The inputs and baseline are in `fixtures/eval/`.

## Summary

| Metric | lovely-mermaid 0.3.3 | Meruni (current) | Notes |
| --- | ---: | ---: | --- |
| Rendered | 20 / 22 | 22 / 22 | All 11 types (the reference lacks Gantt and XY charts) |
| All required elements present | 6 / 22 | 22 / 22 | Each case uses `mustContain` to check nodes, labels, attributes, and branch names |
| Within narrow width | 10 / 22 | 22 / 22 | `lovely-mermaid` does not reflow, so only its natural width counts |
| Total warnings | 18 | 5 | Meruni reports omitted icons, static animation steps, and explicit collapse |

## Results by case

| Case | Type | lovely-mermaid (W×H / warnings / missing) | Meruni (W×H / warnings / missing) | Meruni narrow layout | Time (lovely vs Meruni, ms) |
| --- | --- | --- | --- | --- | --- |
| [flow-microservices-gateway](#flow-microservices-gateway) | flowchart | 126×16 / 0 / 0 | 79×19 / 0 / 0 | 70 columns → 70×18 | 0.340 vs 0.347 (1.0×) |
| [flow-microservices-collapsed](#flow-microservices-collapsed) | flowchart | 126×16 / 0 / 1 | 75×15 / 2 / 0 | 80 columns → 75×15 | 0.315 vs 0.885 (0.4×) |
| [flow-ci-cd-pipeline](#flow-ci-cd-pipeline) | flowchart | 105×10 / 0 / 0 | 107×10 / 0 / 0 | 80 columns → 79×12 | 0.142 vs 0.035 (4.1×) |
| [flow-event-sourcing-loop](#flow-event-sourcing-loop) | flowchart | 122×10 / 0 / 0 | 123×10 / 0 / 0 | 90 columns → 88×12 | 0.152 vs 0.035 (4.4×) |
| [flow-mixed-nested-subgraphs](#flow-mixed-nested-subgraphs) | flowchart | 27×39 / 0 / 0 | 50×24 / 0 / 0 | 80 columns → 50×24 | 0.155 vs 0.080 (1.9×) |
| [flow-dense-bipartite-scoped](#flow-dense-bipartite-scoped) | flowchart | 28×26 / 0 / 0 | 63×98 / 0 / 0 | 60 columns → 45×98 | 0.136 vs 0.383 (0.4×) |
| [flow-rich-v2-metadata](#flow-rich-v2-metadata) | flowchart | 66×15 / 1 / 2 | 82×4 / 2 / 0 | 80 columns → 66×5 | 0.120 vs 0.029 (4.2×) |
| [flow-go-module-visibility](#flow-go-module-visibility) | flowchart | 99×10 / 0 / 1 | 111×10 / 0 / 0 | 80 columns → 71×11 | 0.120 vs 0.043 (2.8×) |
| [seq-oauth-pkce-flow](#seq-oauth-pkce-flow) | sequence | 174×51 / 1 / 7 | 102×61 / 0 / 0 | 120 columns → 102×61 | 0.633 vs 0.143 (4.4×) |
| [seq-distributed-saga](#seq-distributed-saga) | sequence | 81×54 / 0 / 0 | 75×54 / 0 / 0 | 120 columns → 75×54 | 0.339 vs 0.107 (3.2×) |
| [state-order-lifecycle](#state-order-lifecycle) | state | 43×43 / 0 / 1 | 28×58 / 0 / 0 | 80 columns → 28×58 | 0.212 vs 1.702 (0.1×) |
| [state-parallel-media-player](#state-parallel-media-player) | state | 42×39 / 0 / 1 | 60×33 / 0 / 0 | 45 columns → 22×68 | 0.219 vs 0.091 (2.4×) |
| [class-compiler-ir](#class-compiler-ir) | class | 70×28 / 0 / 4 | 69×33 / 0 / 0 | 80 columns → 69×33 | 0.213 vs 0.064 (3.3×) |
| [class-plugin-architecture-lr](#class-plugin-architecture-lr) | class | 101×9 / 1 / 1 | 78×11 / 0 / 0 | 100 columns → 78×11 | 0.156 vs 0.046 (3.4×) |
| [er-ecommerce-schema](#er-ecommerce-schema) | er | 106×17 / 4 / 4 | 104×35 / 0 / 0 | 80 columns → 54×39 | 0.259 vs 0.080 (3.3×) |
| [er-social-graph-cycles](#er-social-graph-cycles) | er | 21×9 / 3 / 4 | 38×25 / 0 / 0 | 60 columns → 38×25 | 0.053 vs 0.043 (1.3×) |
| [git-release-train](#git-release-train) | gitgraph | 47×9 / 7 / 4 | 58×15 / 0 / 0 | 80 columns → 58×15 | 0.094 vs 0.026 (3.6×) |
| [timeline-product-roadmap](#timeline-product-roadmap) | timeline | 50×11 / 0 / 2 | 37×16 / 0 / 0 | 32 columns → 32×16 | 0.132 vs 0.021 (6.2×) |
| [mindmap-system-architecture](#mindmap-system-architecture) | mindmap | 23×11 / 0 / 3 | 29×12 / 1 / 0 | 32 columns → 29×12 | 0.107 vs 0.015 (7.4×) |
| [pie-latency-breakdown](#pie-latency-breakdown) | pie | 60×7 / 1 / 1 | 60×7 / 0 / 0 | 44 columns → 44×7 | 0.115 vs 0.013 (8.6×) |
| [gantt-release-schedule](#gantt-release-schedule) | gantt | Unsupported (`null`) | 73×13 / 0 / 0 | 56 columns → 56×13 | — vs 0.024 |
| [xychart-throughput-latency](#xychart-throughput-latency) | xychart | Unsupported (`null`) | 38×15 / 0 / 0 | 42 columns → 38×15 | — vs 0.035 |

## Verification commands

```sh
# Check invariants for all 22 examples offline without npm packages.
node scripts/eval-complex.mjs --check

# Print the comparison and regenerate the Markdown and HTML previews.
node scripts/eval-complex.mjs --write-docs

# Optional: recapture the lovely-mermaid@0.3.3 baseline.
ref_dir=$(mktemp -d)
npm install --prefix "$ref_dir" --ignore-scripts --no-audit lovely-mermaid@0.3.3
node scripts/eval-complex.mjs --refresh-ref "$ref_dir/node_modules/lovely-mermaid" --write-docs
```

## Rendered examples

### flow-microservices-gateway

**Microservice gateway across three tiers** (flowchart) — Cross-frame calls across three tiers, mixed directions, two-way synchronization, and dashed telemetry. Source: [flow-microservices-gateway.mmd](../fixtures/eval/flow-microservices-gateway.mmd)

- `lovely-mermaid@0.3.3`: 126×16 (cells: 2016, crossings: 0, bends: 4, warnings: 0)
- `Meruni`: 79×19 (cells: 1501, crossings: 4, bends: 26, legends: 0, warnings: 0); at 70 columns, reflows to 70×18

`lovely-mermaid@0.3.3` output:

```text
                                                                                                             ┌ Data Plane ───┐
                                                                                                             │               │
                                                         ┌ Core Services ───────────────────┐                │╭──────────╮   │
                                                         │                                  │                ││ Postgres │   │
┌ Edge Gateway ─────────────────────────────────────┐    │                 ┌─────────────┐  │                │╰──────────╯   │
│                                                   │    │             ┌──▶│ Billing Svc │  │                │               │
│┌────────────┐    ┌────────────┐    ┌─────────────┐│    │┌───────────┐│   └─────────────┘  │ trace / audit  │╭─────────────╮│
││ WAF Filter ├───▶│ API Router ◄───▶│ OAuth2 Auth │├───▶││ Order Svc ├┤                    ◄───────────────▶││ Redis Cache ││
│└────────────┘    └────────────┘    └─────────────┘│    │└───────────┘│   ┌───────────────┐│                │╰─────────────╯│
└─────────────────────────▲─────────────────────────┘    │             └──▶│ Inventory Svc ││                │               │
                          │                              │                 └───────────────┘│                │┌─────────────┐│
                          │                              └──────────────────────────────────┘                ││ Metrics Bus ││
                          │                                                                                  │└─────────────┘│
                          │                                                                                  └───────────────┘
                          │                                                                                          ▲
                          └──────────────────────────────────────────────────────────────────────────────────────────┘
```

`Meruni` output:

```text
┌ Edge Gateway ──┐                                           ┌ Data Plane ────┐
│┌────────────┐  │                                           │  ╭──────────╮  │
││ WAF Filter │  │                                           │┌▶│ Postgres │  │
│└─────┬──────┘  │   ┌ Core Services ────────────────────┐   ││ ╰──────────╯  │
│      │         │   │          ┌───────────┐            │   ││               │
│      │         │   │        ┌▶│           ├────────────╪───╪┤               │
│      ▼         │   │        │ │ Order Svc ├╌╌╌ trace ╌╌╪╌╌┐││               │
│┌────────────┐  │   │        │ └─────┬─────┘ ┌──────────╪──╪╪┘┌─────────────┐│
││            ├──╪───╪────────┘       │       │          │  └╪▶│             ││
││ API Router ├──╪──┐│        ┌───────┴───────╪┐         │ ┌╌╪▶│ Metrics Bus ││
│└────────────┘  │  ││        ▼       ┌───────┘▼         │ ╎ │ └─────────────┘│
│      ▲         │  ││ ┌─────────────┐│┌───────────────┐ │ ╎ │                │
│      └┐        │  └╪▶│             ├┘│ Inventory Svc │◄╪─╪┐│                │
│       ▼        │   │ │ Billing Svc ├┐└───────────────┘ │ ╎││                │
│┌─────────────┐ │   │ └─────────────┘└╌╌╌╌╌ audit ╌╌╌╌╌╌╪╌┘││ ╭─────────────╮│
││ OAuth2 Auth │◄╪──┐└───────────────────────────────────┘ ┌╪╪▶│             ││
│└─────────────┘ │  └──────────────────────────────────────┘└╪▶│ Redis Cache ││
└────────────────┘                                           │ ╰─────────────╯│
                                                             └────────────────┘
```

### flow-microservices-collapsed

**Microservice gateway with explicit collapse (view: collapsed)** (flowchart) — Edge and Data collapse to [3 nodes] summaries while Core stays expanded, with diagnostics and an 80-column limit. Source: [flow-microservices-collapsed.mmd](../fixtures/eval/flow-microservices-collapsed.mmd)

- `lovely-mermaid@0.3.3`: 126×16 (cells: 2016, crossings: 0, bends: 4, warnings: 0; missing from reference: `[3 nodes]`)
- `Meruni`: 75×15 (cells: 1125, crossings: 10, bends: 24, legends: 0, warnings: 2); at 80 columns, reflows to 75×15

`lovely-mermaid@0.3.3` output:

```text
                                                                                                             ┌ Data Plane ───┐
                                                                                                             │               │
                                                         ┌ Core Services ───────────────────┐                │╭──────────╮   │
                                                         │                                  │                ││ Postgres │   │
┌ Edge Gateway ─────────────────────────────────────┐    │                 ┌─────────────┐  │                │╰──────────╯   │
│                                                   │    │             ┌──▶│ Billing Svc │  │                │               │
│┌────────────┐    ┌────────────┐    ┌─────────────┐│    │┌───────────┐│   └─────────────┘  │ trace / audit  │╭─────────────╮│
││ WAF Filter ├───▶│ API Router ◄───▶│ OAuth2 Auth │├───▶││ Order Svc ├┤                    ◄───────────────▶││ Redis Cache ││
│└────────────┘    └────────────┘    └─────────────┘│    │└───────────┘│   ┌───────────────┐│                │╰─────────────╯│
└─────────────────────────▲─────────────────────────┘    │             └──▶│ Inventory Svc ││                │               │
                          │                              │                 └───────────────┘│                │┌─────────────┐│
                          │                              └──────────────────────────────────┘                ││ Metrics Bus ││
                          │                                                                                  │└─────────────┘│
                          │                                                                                  └───────────────┘
                          │                                                                                          ▲
                          └──────────────────────────────────────────────────────────────────────────────────────────┘
```

`Meruni` output:

```text
                    ┌ Core Services ────────────────────┐
                    │          ┌───────────┐            │
                    │        ┌▶│           ├────────────╪─┐
                    │        │ │ Order Svc ├╌╌╌ trace ╌╌╪┐│  ┌────────────┐
┌──────────────┐    │        │ └─────┬─────┘            │╎│┌▶│            │
│              ├────╪────────┘       │                  │╎└╪▶│            │
│ Edge Gateway ├───┐│                │       ┌──────────╪╪─╪▶│ Data Plane │
│  [3 nodes]   │◄─┐││        ┌───────┴───────╪┐         │╎┌╪▶│ [3 nodes]  │
└──────────────┘  │││        ▼       ┌───────┘▼         │└╪╪▶│            │
                  │││ ┌─────────────┐│┌───────────────┐ │┌╪╪▶│            │
                  │└╪▶│             ├┘│ Inventory Svc │◄╪╪┘│ └────────────┘
                  │ │ │ Billing Svc ├┐└───────────────┘ │╎ │
                  │ │ └─────────────┘└╌╌╌╌╌ audit ╌╌╌╌╌╌╪┘ │
                  │ └───────────────────────────────────┘  │
                  └────────────────────────────────────────┘
```

### flow-ci-cd-pipeline

**CI/CD pipeline with joins and two back edges** (flowchart) — Conditional branches, labeled joins, a shared LR return trunk, and a thick main path. Source: [flow-ci-cd-pipeline.mmd](../fixtures/eval/flow-ci-cd-pipeline.mmd)

- `lovely-mermaid@0.3.3`: 105×10 (cells: 1050, crossings: 0, bends: 7, warnings: 0)
- `Meruni`: 107×10 (cells: 1070, crossings: 0, bends: 7, legends: 0, warnings: 0); at 80 columns, reflows to 79×12

`lovely-mermaid@0.3.3` output:

```text
                ┌───────────────┐
            ┏━━▶│ Lint & Format ├┐
┌──────────┐┃   └───────────────┘│pass  ┌─────────────────┐    ╔══════════════╗ healthy  ┌──────────────┐
│ Git Push ├┫                    ├─────▶│ Container Build ├━━━▶║ Canary Check ╟─────────▶│ Prod Rollout │
└──────────┘┃   ┌────────────┐   │      └─────────────────┘    ╚═══════╤══════╝          └───────┬──────┘
      ▲     ┗━━▶│ Unit Tests ├───┘                                     │                         │
      │         └────────────┘                                         │                         │
      │                                                                │                         │
      ├───────────────────────────── fix ──────────────────────────────┘                         │
      └─────────────────────────────────────── rollback ─────────────────────────────────────────┘
```

`Meruni` output:

```text
                 ┌───────────────┐ pass
             ┏━━▶│ Lint & Format ├──────┐
 ┌──────────┐┃   └───────────────┘      │ ┌─────────────────┐    ╔══════════════╗  healthy ┌──────────────┐
 │ Git Push ├┤                          ├▶│ Container Build ├━━━▶║ Canary Check ╟─────────▶│ Prod Rollout │
 └──────────┘┃    ┌────────────┐  pass  │ └─────────────────┘    ╚══════╤═══════╝          └──────┬───────┘
      ▲      ┗━━━▶│ Unit Tests ├────────┘                               │                         │
      │           └────────────┘                                        │                         │
      │                                                                 │                         │
      ├────────────────────────────── fix ──────────────────────────────┘                         │
      └──────────────────────────────────────── rollback ─────────────────────────────────────────┘
```

### flow-event-sourcing-loop

**Event sourcing loop with two entry points** (flowchart) — Two zero-indegree roots, cycle breaking for layering, outer return lanes, bilingual labels, and 90-column word wrapping. Source: [flow-event-sourcing-loop.mmd](../fixtures/eval/flow-event-sourcing-loop.mmd)

- `lovely-mermaid@0.3.3`: 122×10 (cells: 1220, crossings: 0, bends: 5, warnings: 0)
- `Meruni`: 123×10 (cells: 1230, crossings: 0, bends: 5, legends: 0, warnings: 0); at 90 columns, reflows to 88×12

`lovely-mermaid@0.3.3` output:

```text
                                                            ┌────────────┐
                                                        ┌──▶│ Read Model │
┌────────────────┐    ┌───────────────┐    ╭───────────╮│   └────────────┘
│ State Snapshot ├───▶│ State Reducer ├───▶│ Event Log ├┤
└────────────────┘    └───────────────┘    ╰───────────╯│   ┌──────────────┐    ┌─────────────┐ 重试  ┌──────────────────┐
                              ▲                         └──▶│ Outbox Queue ├───▶│ Side Effect ├──────▶│ External Command │
                              │                             └──────────────┘    └──────┬──────┘       └─────────┬────────┘
                              │                                                        │                        │
                              ├──────────────────────── 反馈 ──────────────────────────┘                        │
                              └─────────────────────────────────────────────────────────────────────────────────┘
```

`Meruni` output:

```text
                                                              ┌────────────┐
                                                         ┌───▶│ Read Model │
 ┌────────────────┐    ┌───────────────┐    ╭───────────╮│    └────────────┘
 │ State Snapshot ├───▶│ State Reducer ├───▶│ Event Log ├┤
 └────────────────┘    └───────────────┘    ╰───────────╯│   ┌──────────────┐    ┌─────────────┐  重试 ┌──────────────────┐
                               ▲                         └──▶│ Outbox Queue ├───▶│ Side Effect ├──────▶│ External Command │
                               │                             └──────────────┘    └──────┬──────┘       └────────┬─────────┘
                               │                                                        │                       │
                               ├───────────────────────── 反馈 ─────────────────────────┘                       │
                               └────────────────────────────────────────────────────────────────────────────────┘
```

### flow-mixed-nested-subgraphs

**Three nested levels with mixed directions and Chinese edge labels** (flowchart) — Nested TD/LR subgraphs, gates across levels, and Chinese labels along the top edge. Source: [flow-mixed-nested-subgraphs.mmd](../fixtures/eval/flow-mixed-nested-subgraphs.mmd)

- `lovely-mermaid@0.3.3`: 27×39 (cells: 1053, crossings: 0, bends: 2, warnings: 0)
- `Meruni`: 50×24 (cells: 1200, crossings: 2, bends: 8, legends: 0, warnings: 0); at 80 columns, reflows to 50×24

`lovely-mermaid@0.3.3` output:

```text
         ┌────────┐
         │ 调度器 │
         └────┬───┘
              │
              │
      ┌ 构建阶段 ────┐
      │┌ 执行引擎 ──┐│
      ││┌──────────┐││
      │││ 拉取源码 │││
      ││└─────┬────┘││
      ││      │     ││
      ││      ▼     ││
      ││┌──────────┐││
      │││ 增量编译 │││
      ││└──────────┘││
      │└──────┬─────┘│
      │       │      │
      │       ▼      │
      │┌ 质量门禁 ──┐│
      ││┌──────────┐││
      │││ 安全扫描 │││
      ││└─────┬────┘││
      ││      │     ││
      ││      ▼     ││
      ││┌──────────┐││
      │││ 制品签名 │││
      ││└──────────┘││
      │└──────┬─────┘│
      │       │      │
      │       ▼      │
      │ ┌──────────┐ │
      │ │ 产物归档 │ │
      │ └──────────┘ │
      └───────┬──────┘
      ┌───────┴──────┐
      ▼              ▼告警
┌──────────┐   ┌──────────┐
│ 上线发布 │   │ 值班通知 │
└──────────┘   └──────────┘
```

`Meruni` output:

```text
                    ┌────────┐
                    │ 调度器 │
                    └───┬────┘
                        │
                        │
┌ 构建阶段 ─────────────┴────────────────────────┐
│ ┌ 执行引擎 ───┐  ┌ 质量门禁 ────┐              │
│ │┌──────────┐ │  │ ┌──────────┐ │              │
│ ││ 拉取源码 │ │ ┌╪▶│ 安全扫描 │ │              │
│ │└────┬─────┘ │ ││ └────┬┬────┘ │              │
│ │     │       │ ││      ││ 告警 │              │
│ │     ▼       │ ││      ▼└──────╪┐             │
│ │┌──────────┐ │ ││ ┌──────────┐ ││ ┌──────────┐│
│ ││ 增量编译 ├─╪─┘│ │ 制品签名 ├─╪╪▶│ 产物归档 ││
│ │└──────────┘ │  │ └──────────┘ ││ └────┬─────┘│
│ └─────────────┘  │              ││      │      │
│                  └──────────────┘│      │      │
│                             ┌────┘      │      │
└─────────────────────────────╪───────────╪──────┘
                 ┌────────────╪───────────┘
                 ▼            ▼
            ┌──────────┐ ┌──────────┐
            │ 上线发布 │ │ 值班通知 │
            └──────────┘ └──────────┘
```

### flow-dense-bipartite-scoped

**Complete 6×6 bipartite graph across subgraphs** (flowchart) — 36 individually traceable edges, track reuse at 60 columns, and no missing endpoints. Source: [flow-dense-bipartite-scoped.mmd](../fixtures/eval/flow-dense-bipartite-scoped.mmd)

- `lovely-mermaid@0.3.3`: 28×26 (cells: 728, crossings: 0, bends: 0, warnings: 0)
- `Meruni`: 63×98 (cells: 6174, crossings: 225, bends: 72, legends: 0, warnings: 0); at 60 columns, reflows to 45×98

`lovely-mermaid@0.3.3` output:

```text
┌ Producer ┐    ┌ Consumer ┐
│          │    │          │
│  ┌────┐  │    │  ┌────┐  │
│  │ P1 │  │    │  │ C1 │  │
│  └────┘  │    │  └────┘  │
│          │    │          │
│  ┌────┐  │    │  ┌────┐  │
│  │ P2 │  │    │  │ C2 │  │
│  └────┘  │    │  └────┘  │
│          │    │          │
│  ┌────┐  │    │  ┌────┐  │
│  │ P3 │  │    │  │ C3 │  │
│  └────┘  │    │  └────┘  │
│          ├───▶│          │
│  ┌────┐  │    │  ┌────┐  │
│  │ P4 │  │    │  │ C4 │  │
│  └────┘  │    │  └────┘  │
│          │    │          │
│  ┌────┐  │    │  ┌────┐  │
│  │ P5 │  │    │  │ C5 │  │
│  └────┘  │    │  └────┘  │
│          │    │          │
│  ┌────┐  │    │  ┌────┐  │
│  │ P6 │  │    │  │ C6 │  │
│  └────┘  │    │  └────┘  │
└──────────┘    └──────────┘
```

`Meruni` output:

```text
┌ Producer ┐                                       ┌ Consumer ┐
│          │                                       │          │
│          │                                       │  ┌────┐  │
│  ┌────┐  │                                    ┌──╪─▶│    │  │
│  │    ├──╪────────────────────────────────────┘  │  │    │  │
│  │    │  │                     ┌─────────────────╪─▶│    │  │
│  │    ├──╪────────────────────┐│                 │  │    │  │
│  │    │  │                    ││┌────────────────╪─▶│    │  │
│  │    ├──╪───────────────────┐│││                │  │ C1 │  │
│  │ P1 │  │                   ││││ ┌──────────────╪─▶│    │  │
│  │    ├──╪──────────────────┐││││ │              │  │    │  │
│  │    │  │                  │││││ │  ┌───────────╪─▶│    │  │
│  │    ├──╪─────────────────┐│││││ │  │           │  │    │  │
│  │    │  │                 ││││││ │  │   ┌───────╪─▶│    │  │
│  │    ├──╪────────────────┐││││││ │  │   │       │  └────┘  │
│  └────┘  │                │││││││ │  │   │       │          │
│          │                │││││││ │  │   │       │          │
│          │                │││││││ │  │   │       │          │
│          │                │││││││ │  │   │       │  ┌────┐  │
│  ┌────┐  │                ││││└╪╪─╪──╪───╪───────╪─▶│    │  │
│  │    ├──╪────────────────╪╪╪╪─┘│ │  │   │       │  │    │  │
│  │    │  │               ┌╪╪╪╪──╪─╪──╪───╪───────╪─▶│    │  │
│  │    ├──╪───────────────┘││││  │ │  │   │       │  │    │  │
│  │    │  │                ││││  │┌╪──╪───╪───────╪─▶│    │  │
│  │    ├──╪──────────────┐ ││││  │││  │   │       │  │ C2 │  │
│  │ P2 │  │              │ ││││  │││┌─╪───╪───────╪─▶│    │  │
│  │    ├──╪─────────────┐│ ││││  ││││ │   │       │  │    │  │
│  │    │  │             ││ ││││  ││││ │┌──╪───────╪─▶│    │  │
│  │    ├──╪────────────┐││ ││││  ││││ ││  │       │  │    │  │
│  │    │  │            │││ ││││  ││││ ││  │┌──────╪─▶│    │  │
│  │    ├──╪───────────┐│││ ││││  ││││ ││  ││      │  └────┘  │
│  └────┘  │           ││││ ││││  ││││ ││  ││      │          │
│          │           ││││ ││││  ││││ ││  ││      │          │
│          │           ││││ ││││  ││││ ││  ││      │          │
│          │           ││││ ││││  ││││ ││  ││      │  ┌────┐  │
│  ┌────┐  │           ││││ │││└──╪╪╪╪─╪╪──╪╪──────╪─▶│    │  │
│  │    ├──╪───────────╪╪╪╪─╪╪╪───┘│││ ││  ││      │  │    │  │
│  │    │  │           │││└─╪╪╪────╪╪╪─╪╪──╪╪──────╪─▶│    │  │
│  │    ├──╪───────────╪╪╪──╪╪╪────┘││ ││  ││      │  │    │  │
│  │    │  │          ┌╪╪╪──╪╪╪─────╪╪─╪╪──╪╪──────╪─▶│    │  │
│  │    ├──╪──────────┘│││  │││     ││ ││  ││      │  │ C3 │  │
│  │ P3 │  │           │││  │││     ││┌╪╪──╪╪──────╪─▶│    │  │
│  │    ├──╪─────────┐ │││  │││     │││││  ││      │  │    │  │
│  │    │  │         │ │││  │││     │││││┌─╪╪──────╪─▶│    │  │
│  │    ├──╪────────┐│ │││  │││     ││││││ ││      │  │    │  │
│  │    │  │        ││ │││  │││     ││││││ ││┌─────╪─▶│    │  │
│  │    ├──╪───────┐││ │││  │││     ││││││ │││     │  └────┘  │
│  └────┘  │       │││ │││  │││     ││││││ │││     │          │
│          │       │││ │││  │││     ││││││ │││     │          │
│          │       │││ │││  │││     ││││││ │││     │          │
│          │       │││ │││  │││     ││││││ │││     │  ┌────┐  │
│  ┌────┐  │       │││ │││  ││└─────╪╪╪╪╪╪─╪╪╪─────╪─▶│    │  │
│  │    ├──╪───────╪╪╪─╪╪╪──╪╪──────┘│││││ │││     │  │    │  │
│  │    │  │       │││ ││└──╪╪───────╪╪╪╪╪─╪╪╪─────╪─▶│    │  │
│  │    ├──╪───────╪╪╪─╪╪───╪╪───────┘││││ │││     │  │    │  │
│  │    │  │       ││└─╪╪───╪╪────────╪╪╪╪─╪╪╪─────╪─▶│    │  │
│  │    ├──╪───────╪╪──╪╪───╪╪────────┘│││ │││     │  │ C4 │  │
│  │ P4 │  │      ┌╪╪──╪╪───╪╪─────────╪╪╪─╪╪╪─────╪─▶│    │  │
│  │    ├──╪──────┘││  ││   ││         │││ │││     │  │    │  │
│  │    │  │       ││  ││   ││         │││┌╪╪╪─────╪─▶│    │  │
│  │    ├──╪─────┐ ││  ││   ││         │││││││     │  │    │  │
│  │    │  │     │ ││  ││   ││         │││││││┌────╪─▶│    │  │
│  │    ├──╪────┐│ ││  ││   ││         ││││││││    │  └────┘  │
│  └────┘  │    ││ ││  ││   ││         ││││││││    │          │
│          │    ││ ││  ││   ││         ││││││││    │          │
│          │    ││ ││  ││   ││         ││││││││    │          │
│          │    ││ ││  ││   ││         ││││││││    │  ┌────┐  │
│  ┌────┐  │    ││ ││  ││   │└─────────╪╪╪╪╪╪╪╪────╪─▶│    │  │
│  │    ├──╪────╪╪─╪╪──╪╪───╪──────────┘│││││││    │  │    │  │
│  │    │  │    ││ ││  │└───╪───────────╪╪╪╪╪╪╪────╪─▶│    │  │
│  │    ├──╪────╪╪─╪╪──╪────╪───────────┘││││││    │  │    │  │
│  │    │  │    ││ │└──╪────╪────────────╪╪╪╪╪╪────╪─▶│    │  │
│  │    ├──╪────╪╪─╪───╪────╪────────────┘│││││    │  │ C5 │  │
│  │ P5 │  │    │└─╪───╪────╪─────────────╪╪╪╪╪────╪─▶│    │  │
│  │    ├──╪────╪──╪───╪────╪─────────────┘││││    │  │    │  │
│  │    │  │   ┌╪──╪───╪────╪──────────────╪╪╪╪────╪─▶│    │  │
│  │    ├──╪───┘│  │   │    │              ││││    │  │    │  │
│  │    │  │    │  │   │    │              ││││┌───╪─▶│    │  │
│  │    ├──╪──┐ │  │   │    │              │││││   │  └────┘  │
│  └────┘  │  │ │  │   │    │              │││││   │          │
│          │  │ │  │   │    │              │││││   │          │
│          │  │ │  │   │    │              │││││   │          │
│          │  │ │  │   │    │              │││││   │  ┌────┐  │
│  ┌────┐  │  │ │  │   │    └──────────────╪╪╪╪╪───╪─▶│    │  │
│  │    ├──╪──╪─╪──╪───╪───────────────────┘││││   │  │    │  │
│  │    │  │  │ │  │   └────────────────────╪╪╪╪───╪─▶│    │  │
│  │    ├──╪──╪─╪──╪────────────────────────┘│││   │  │    │  │
│  │    │  │  │ │  └─────────────────────────╪╪╪───╪─▶│    │  │
│  │    ├──╪──╪─╪────────────────────────────┘││   │  │ C6 │  │
│  │ P6 │  │  │ └─────────────────────────────╪╪───╪─▶│    │  │
│  │    ├──╪──╪───────────────────────────────┘│   │  │    │  │
│  │    │  │  └────────────────────────────────╪───╪─▶│    │  │
│  │    ├──╪───────────────────────────────────┘   │  │    │  │
│  │    │  │ ┌─────────────────────────────────────╪─▶│    │  │
│  │    ├──╪─┘                                     │  └────┘  │
│  └────┘  │                                       │          │
│          │                                       │          │
└──────────┘                                       └──────────┘
```

### flow-rich-v2-metadata

**Mermaid v2 shapes, multiline Markdown, and style metadata** (flowchart) — Node properties, multiline Markdown labels, multi-key edge annotations, linkStyle, classes, and safe links. Source: [flow-rich-v2-metadata.mmd](../fixtures/eval/flow-rich-v2-metadata.mmd)

- `lovely-mermaid@0.3.3`: 66×15 (cells: 990, crossings: 0, bends: 2, warnings: 1; missing from reference: `Check`, `[1]`)
- `Meruni`: 82×4 (cells: 328, crossings: 0, bends: 4, legends: 0, warnings: 2); at 80 columns, reflows to 66×5

`lovely-mermaid@0.3.3` output:

```text
╭──────────────────────╮
│ API Gateway\nprimary │
│         edge         │
╰──────────────────────╯


┌────┐
│ e1 │
└────┘

┌──────┐                 lookup  ╭─────────────╮    ╔════════════╗
│ Auth ├────────────────────────▶│ Redis Cache o───×║ Task Queue ║
└───┬──┘                         ╰─────────────╯    ╚════════════╝
    ╎                                                      ▲
    └╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌ async ╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌┘
```

`Meruni` output:

```text
╭──────────────╮        ╔════════════╗           ╭─────────────╮    ╔════════════╗
│ API Gateway  ├━ [1] ━▶║            ╟─ lookup ─▶│ Redis Cache o───×║            ║
│ primary edge │        ║ Auth Check ╟╌┐         ╰─────────────╯  ┌▶║ Task Queue ║
╰──────────────╯        ╚════════════╝ └╌╌╌╌╌╌╌╌╌ async ╌╌╌╌╌╌╌╌╌╌┘ ╚════════════╝
```

### flow-go-module-visibility

**Go module package visibility with dual horizontal bypasses** (flowchart) — Two labeled horizontal bypasses, three labeled local branches, dotted vs solid arrows, reversed edge order, and 80-column word wrapping. Source: [flow-go-module-visibility.mmd](../fixtures/eval/flow-go-module-visibility.mmd)

- `lovely-mermaid@0.3.3`: 99×10 (cells: 990, crossings: 0, bends: 5, warnings: 0; missing from reference: `允许导入`)
- `Meruni`: 111×10 (cells: 1110, crossings: 0, bends: 8, legends: 0, warnings: 0); at 80 columns, reflows to 71×11

`lovely-mermaid@0.3.3` output:

```text
┌──────────┐
│ 外部模块 ├──────────────┐          ┌─────────────────────┐
└─────┬────┘              │入口装配  │ 公开包 (根子目录 或 │ 封装内部实现  ┌──────────────────────┐
      ╎                   ├─────────▶│        pkg/)        ├──────────────▶│ internal/ (私有实现) │
┌────────────────────────┐│          └─────────────────────┘               └──────────────────────┘
│ cmd/app (package main) ├┘                                                            ▲
└────────────┬───────────┘                                                             │
      ╎      │                                                                         │
      ╎      └─────────────────────────────── 入口装配 ────────────────────────────────┤
      └╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌ 编译禁止 ╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌┘
```

`Meruni` output:

```text
       ┌──────────┐
       │          ├╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌ 编译禁止 ╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌┐
       │ 外部模块 ├────────┐                                                         ╎ ┌──────────────────────┐
       └──────────┘        │             ┌───────────────────────────┐               └▶│                      │
                           └─ 允许导入 ─▶│                           ├─ 封装内部实现 ─▶│ internal/ (私有实现) │
                           ┌─ 入口装配 ─▶│ 公开包 (根子目录 或 pkg/) │               ┌▶│                      │
┌────────────────────────┐ │             └───────────────────────────┘               │ └──────────────────────┘
│                        ├─┘                                                         │
│ cmd/app (package main) ├──────────────────────── 入口装配 ─────────────────────────┘
└────────────────────────┘
```

### seq-oauth-pkce-flow

**OAuth2 and PKCE authorization sequence** (sequence) — Five participants, role types, box groups, autonumber, nested alt/loop, create/destroy, and a wide Note over. Source: [seq-oauth-pkce-flow.mmd](../fixtures/eval/seq-oauth-pkce-flow.mmd)

- `lovely-mermaid@0.3.3`: 174×51 (cells: 8874, crossings: 0, bends: 0, warnings: 1; missing from reference: `SPA`, `Auth`, `Token`, `Client Zone`, `create Token`, `destroy Token`, `access_token & refresh_token`)
- `Meruni`: 102×61 (cells: 6222, crossings: 9, bends: 0, legends: 0, warnings: 0); at 120 columns, reflows to 102×61

`lovely-mermaid@0.3.3` output:

```text
┌──────┐ ┌──────────────────────────┐ ┌──────────────────────────┐ ┌──────────────────────────┐            ┌─────┐                      ┌────┐                 ┌───┐  ┌─────┐
│ User │ │ App@{"type":"boundary",… │ │ AS@{"type":"control","a… │ │ API@{"type":"database",… │            │ App │                      │ AS │                 │ W │  │ API │
└───┬──┘ └─────────────┬────────────┘ └─────────────┬────────────┘ └─────────────┬────────────┘            └──┬──┘                      └──┬─┘                 └─┬─┘  └──┬──┘
    │                  │                            │                            │                            │                            │                     │       │
    │                  │                          1. click login                 │                            │                            │                     │       │
    ├────────────────────────────────────────────────────────────────────────────────────────────────────────▶│                            │                     │       │
    │                  │                            │                            │                            │                            │                     │       │
    │                  │                            │                            │  ┌───────────────────────────────────────────────────┐  │                     │       │
    │                  │                            │                            │  │ generate PKCE verifier and S256 challenge locally │  │                     │       │
    │                  │                            │                            │  └───────────────────────────────────────────────────┘  │                     │       │
    │                  │                            │                            │                            │                            │                     │       │
    │                  │                            │                            │                            │  2. authorize(challenge)   │                     │       │
    │                  │                            │                            │                            ├───────────────────────────▶║                     │       │
    │                  │                            │                            │                            │                            ║                     │       │
    │                  │                            │                            │                            │        3. auth_code        ║                     │       │
    │                  │                            │                            │                            │◄╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╢                     │       │
    │                  │                            │                            │                            │                            │                     │       │
    │                  │                            │                            │                            │           4. exchange(code, verifier)            │       │
    │                  │                            │                            │                            ├─────────────────────────────────────────────────▶║       │
    │                  │                            │                            │                            │                            │                     ║       │
    │                  │                            │                            │                            │                            │5. POST /oauth/token ║       │
    │                  │                            │                            │                            │                            ║◄────────────────────╢       │
    │                  │                            │                            │                            │                            ║                     ║       │
── alt valid verifier ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────║─────────────────────║────────────
    │                  │                            │                            │                            │                            ║                     ║       │
    │                  │                            │                            │                            │                            ║6. access_token &amp ║       │
    │                  │                            │                            │                            │                            ╟╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌▶║       │
    │                  │                            │                            │                            │                            ║                     ║       │
── loop until expiry ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────║─────────────────────║────────────
    │                  │                            │                            │                            │                            ║                     ║       │
    │                  │                            │                            │                            │                    7. GET /v1/profile            ║       │
    │                  │                            │                            │                            ├────────────────────────────║─────────────────────║──────▶║
    │                  │                            │                            │                            │                            ║                     ║       ║
    │                  │                            │                            │                            │                        8. 200 OK                 ║       ║
    │                  │                            │                            │                            │◄╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌║╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌║╌╌╌╌╌╌╌╢
    │                  │                            │                            │                            │                            ║                     ║       │
── end ────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────║─────────────────────║────────────
    │                  │                            │                            │                            │                            ║                     ║       │
── else invalid verifier ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────║─────────────────────║────────────
    │                  │                            │                            │                            │                            ║                     ║       │
    │                  │                            │                            │                            │                            ║9. 400 invalid_grant ║       │
    │                  │                            │                            │                            │                            ╟╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌×║       │
    │                  │                            │                            │                            │                            ║                     ║       │
── end ────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────║─────────────────────║────────────
    │                  │                            │                            │                            │                            │                     ║       │
    │                  │                            │                            │                            │                10. session ready                 ║       │
    │                  │                            │                            │                            │◄╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╢       │
    │                  │                            │                            │                            │                            │                     │       │
┌───┴──┐ ┌─────────────┴────────────┐ ┌─────────────┴────────────┐ ┌─────────────┴────────────┐            ┌──┴──┐                      ┌──┴─┐                 ┌─┴─┐  ┌──┴──┐
│ User │ │ App@{"type":"boundary",… │ │ AS@{"type":"control","a… │ │ API@{"type":"database",… │            │ App │                      │ AS │                 │ W │  │ API │
└──────┘ └──────────────────────────┘ └──────────────────────────┘ └──────────────────────────┘            └─────┘                      └────┘                 └───┘  └─────┘
```

`Meruni` output:

```text
┌─────────┐                ┌────────────┐                ┌───────────┐ ┌────────────┐       ┌───────┐
│ «actor» │                │ «boundary» │                │ «control» │ │ «database» │       │       │
│  User   │                │    SPA     │                │   Auth    │ │    API     │       │ Token │
└────┬────┘                └──────┬─────┘                └─────┬─────┘ └──────┬─────┘       └───────┘
     │                            │                            │              │
── box Client Zone: SPA ──────────────────────────────────────────────────────────────────────────────
     │                            │                            │              │
── end ───────────────────────────────────────────────────────────────────────────────────────────────
     │                            │                            │              │
     │       1. click login       │                            │              │
     ├───────────────────────────▶│                            │              │
     │                            │                            │              │
     │  ┌───────────────────────────────────────────────────┐  │              │
     │  │ generate PKCE verifier and S256 challenge locally │  │              │
     │  └───────────────────────────────────────────────────┘  │              │
     │                            │                            │              │
     │                            │  2. authorize(challenge)   │              │
     │                            ├───────────────────────────▶║              │
     │                            │                            ║              │
     │                            │        3. auth_code        ║              │
     │                            │◄╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╢              │
     │                            │                            │              │
── create Token ──────────────────────────────────────────────────────────────────────────────────────
     │                            │                            │              │                 │
     │                            │                 4. exchange(code, verifier)                 │
     │                            ├────────────────────────────╪──────────────╪────────────────▶║
     │                            │                            │              │                 ║
     │                            │                            │      5. POST /oauth/token      ║
     │                            │                            ║◄─────────────╪─────────────────╢
     │                            │                            ║              │                 ║
── alt valid verifier ────────────────────────────────────────────────────────────────────────────────
     │                            │                            ║              │                 ║
     │                            │                            ║6. access_token & refresh_token ║
     │                            │                            ╟╌╌╌╌╌╌╌╌╌╌╌╌╌╌╪╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌▶║
     │                            │                            ║              │                 ║
── loop until expiry ─────────────────────────────────────────────────────────────────────────────────
     │                            │                            ║              │                 ║
     │                            │            7. GET /v1/profile             │                 ║
     │                            ├────────────────────────────╫─────────────▶║                 ║
     │                            │                            ║              ║                 ║
     │                            │                 8. 200 OK  ║              ║                 ║
     │                            │◄╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╫╌╌╌╌╌╌╌╌╌╌╌╌╌╌╢                 ║
     │                            │                            ║              │                 ║
── end ───────────────────────────────────────────────────────────────────────────────────────────────
     │                            │                            ║              │                 ║
── else invalid verifier ─────────────────────────────────────────────────────────────────────────────
     │                            │                            ║              │                 ║
     │                            │                            ║      9. 400 invalid_grant      ║
     │                            │                            ╟╌╌╌╌╌╌╌╌╌╌╌╌╌╌╪╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌×║
     │                            │                            ║              │                 ║
── end ───────────────────────────────────────────────────────────────────────────────────────────────
     │                            │                            │              │                 ║
── destroy Token ─────────────────────────────────────────────────────────────────────────────────────
     │                            │                            │              │                 ║
     │                            │                      10. session ready    │                 ║
     │                            │◄╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╪╌╌╌╌╌╌╌╌╌╌╌╌╌╌╪╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╢
     │                            │                            │              │
┌────┴────┐                ┌──────┴─────┐                ┌─────┴─────┐ ┌──────┴─────┐       ┌───────┐
│ «actor» │                │ «boundary» │                │ «control» │ │ «database» │       │       │
│  User   │                │    SPA     │                │   Auth    │ │    API     │       │ Token │
└─────────┘                └────────────┘                └───────────┘ └────────────┘       └───────┘
```

### seq-distributed-saga

**Parallel distributed saga with circuit breaker compensation** (sequence) — Parallel par/and fragments, critical/option, break, notes on both sides, self-call retries, and bidirectional and asynchronous messages. Source: [seq-distributed-saga.mmd](../fixtures/eval/seq-distributed-saga.mmd)

- `lovely-mermaid@0.3.3`: 81×54 (cells: 4374, crossings: 0, bends: 2, warnings: 0)
- `Meruni`: 75×54 (cells: 4050, crossings: 4, bends: 2, legends: 0, warnings: 0); at 120 columns, reflows to 75×54

`lovely-mermaid@0.3.3` output:

```text
                ┌───────┐       ┌─────┐              ┌───────┐ ┌──────┐  ┌─────┐
                │ Order │       │ Pay │              │ Stock │ │ Ship │  │ P<< │
                └───┬───┘       └──┬──┘              └───┬───┘ └───┬──┘  └──┬──┘
                    │              │                     │         │        │
┌─────────────────┐ │              │                     │         │        │
│ idempotency key │ │              │                     │         │        │
└─────────────────┘ │              │                     │         │        │
                    │              │                     │         │        │
                    │reserve funds │                     │         │        │
                    ├─────────────▶║                     │         │        │
                    │              ║                     │         │        │
── par parallel checks ────────────║─────────────────────────────────────────────
                    │              ║                     │         │        │
                    │           reserve stock            │         │        │
                    ├──────────────║────────────────────▶│         │        │
                    │              ║                     │         │        │
── and ────────────────────────────║─────────────────────────────────────────────
                    │              ║                     │         │        │
                    │              ║ quote carrier       │         │        │
                    ├──────────────║──────────────────────────────▶│        │
                    │              ║                     │         │        │
── end ────────────────────────────║─────────────────────────────────────────────
                    │              ║                     │         │        │
── critical commit payment ────────║─────────────────────────────────────────────
                    │              ║                     │         │        │
                    │              ╟──╮                  │         │        │
                    │              ║  │ retry 3DS check  │         │        │
                    │              ║◄─╯                  │         │        │
                    │              ║                     │         │        │
                    │              ║    charge confirmed │         │        │
                    │◄╌╌╌╌╌╌╌╌╌╌╌╌╌║╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌┤
                    │              ║                     │         │        │
── option timeout ─────────────────║─────────────────────────────────────────────
                    │              ║                     │         │        │
                    │              ║ ┌────────────────┐  │         │        │
                    │              ║ │ trigger refund │  │         │        │
                    │              ║ └────────────────┘  │         │        │
                    │              ║                     │         │        │
── break abort saga ───────────────║─────────────────────────────────────────────
                    │              ║                     │         │        │
                    │          compensate stock          │         │        │
                    ├╌╌╌╌╌╌╌╌╌╌╌╌╌╌║╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌×│         │        │
                    │              ║                     │         │        │
── end ────────────────────────────║─────────────────────────────────────────────
                    │              ║                     │         │        │
── end ────────────────────────────║─────────────────────────────────────────────
                    │              │                     │         │        │
                 ┌──────────────────────────────────────────────────┐       │
                 │         saga finalized with audit trail          │       │
                 └──────────────────────────────────────────────────┘       │
                    │              │                     │         │        │
                ┌───┴───┐       ┌──┴──┐              ┌───┴───┐ ┌───┴──┐  ┌──┴──┐
                │ Order │       │ Pay │              │ Stock │ │ Ship │  │ P<< │
                └───────┘       └─────┘              └───────┘ └──────┘  └─────┘
```

`Meruni` output:

```text
                ┌───────┐          ┌─────┐              ┌───────┐ ┌──────┐
                │ Order │          │ Pay │              │ Stock │ │ Ship │
                └───┬───┘          └──┬──┘              └───┬───┘ └───┬──┘
                    │                 │                     │         │
┌─────────────────┐ │                 │                     │         │
│ idempotency key │ │                 │                     │         │
└─────────────────┘ │                 │                     │         │
                    │                 │                     │         │
                    │  reserve funds  │                     │         │
                    ├────────────────▶║                     │         │
                    │                 ║                     │         │
── par parallel checks ────────────────────────────────────────────────────
                    │                 ║                     │         │
                    │             reserve stock             │         │
                    ├─────────────────╫────────────────────)│         │
                    │                 ║                     │         │
── and ────────────────────────────────────────────────────────────────────
                    │                 ║                     │         │
                    │                 ║quote carrier        │         │
                    ├─────────────────╫─────────────────────╪────────)│
                    │                 ║                     │         │
── end ────────────────────────────────────────────────────────────────────
                    │                 ║                     │         │
── critical commit payment ────────────────────────────────────────────────
                    │                 ║                     │         │
                    │                 ╟──╮                  │         │
                    │                 ║  │ retry 3DS check  │         │
                    │                 ║◄─╯                  │         │
                    │                 ║                     │         │
                    │charge confirmed ║                     │         │
                    │◄╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌▶╢                     │         │
                    │                 ║                     │         │
── option timeout ─────────────────────────────────────────────────────────
                    │                 ║                     │         │
                    │                 ║ ┌────────────────┐  │         │
                    │                 ║ │ trigger refund │  │         │
                    │                 ║ └────────────────┘  │         │
                    │                 ║                     │         │
── break abort saga ───────────────────────────────────────────────────────
                    │                 ║                     │         │
                    │           compensate stock            │         │
                    ├╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╫╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌×│         │
                    │                 ║                     │         │
── end ────────────────────────────────────────────────────────────────────
                    │                 ║                     │         │
── end ────────────────────────────────────────────────────────────────────
                    │                 │                     │         │
                  ┌─────────────────────────────────────────────────────┐
                  │           saga finalized with audit trail           │
                  └─────────────────────────────────────────────────────┘
                    │                 │                     │         │
                ┌───┴───┐          ┌──┴──┐              ┌───┴───┐ ┌───┴──┐
                │ Order │          │ Pay │              │ Stock │ │ Ship │
                └───────┘          └─────┘              └───────┘ └──────┘
```

### state-order-lifecycle

**Order lifecycle across nested composite states** (state) — Nested states, cross-scope member transitions, choice pseudostates, multiline notes, and back edges. Source: [state-order-lifecycle.mmd](../fixtures/eval/state-order-lifecycle.mmd)

- `lovely-mermaid@0.3.3`: 43×43 (cells: 1849, crossings: 0, bends: 6, warnings: 0; missing from reference: `SLA target: 24h`)
- `Meruni`: 28×58 (cells: 1624, crossings: 0, bends: 19, legends: 0, warnings: 0); at 80 columns, reflows to 28×58

`lovely-mermaid@0.3.3` output:

```text
        ╭───╮  ╭──────────────╮
        │ ● │  │ Order Review │
        ╰─┬─╯  ╰──────────────╯
          │
          ▼
      ╭───────╮
      │ Draft │
      ╰───┬───╯
          │
          ▼submit
    ╭───────────╮
    │ RiskCheck │
    ╰─────┬─────╯
          ├───────────────────────────────┐
          ▼approved                       │
     ╭─────────╮                          │
     │ Picking │                          │
     ╰────┬────╯                          │
          │                               │
          ▼scan                           │
 ┌ Fulfillment ────┐                      │
 │ ┌ Warehouse ┐   │                      │
 │ │╭────────╮ │   │                      │
 │ ││ Packed │ │   │                      │
 │ │╰────────╯ │   │                      │
 │ └─────┬─────┘   │                      │
 │       │         │                      │
 │       ▼handover │                      │
 │  ╭─────────╮    │                      │
 │  │ Shipped │    │                      │
 │  ╰─────────╯    │                      │
 └────────┬────────┘                      │
          ├──────────────────────────────┐│
        ┌─┼──────────────────────────────┼┘
rejected▼ ▼out_of_stock                  │
    ╭───────────╮                        │
    │ Cancelled │                        │
    ╰─────┬─────╯                        │
          │┌─────────────────────────────┘
          ▼▼
        ╭───╮
        │ ● │
        ╰───╯
```

`Meruni` output:

```text
           ╭───╮
           │ ● │
           ╰─┬─╯
             │
            ┌┘
            ▼
        ╭───────╮
        │ Draft │
        ╰───┬───╯
            │
            │submit
            ▼
     ╔══════════════╗
     ║ Order Review ║
     ╚══════╤╤══════╝
            ││
  approved  ││
┌───────────┘└─────────────┐
│┌ Fulfillment ───────────┐│
││ SLA target: 24h        ││
││ auto-escalate on delay ││
││                        ││
││                        ││
││   ┌ Warehouse ───┐     ││
└╪───╪──────┐       │     ││
 │   │      ▼       │     ││
 │   │ ╭─────────╮  │     ││
 │   │ │ Picking │  │     ││
 │   │ ╰────┬────╯  │     ││
 │   │     ┌┘       │     ││
 │   │     ▼scan    │     ││
 │   │ ╭────────╮   │     ││
 │   │ │ Packed │   │     ││
 │   │ ╰───┬┬───╯   │     ││
 │   │     ││       │     ││
 │   │     ││       │     ││
 │   └─────╪╪───────┘     ││
 │         ││out_of_stock ││
 │         ││             ││
 │ handover▼└────┐        ││
 │    ╭─────────╮│        ││
 │    │ Shipped ││        ││
 │    ╰────┬────╯│        ││
 │         │     │        ││
 │  ┌──────┘     │        ││
 └──╪────────────╪────────┘│
    │     ┌──────┘         │
    │     │┌── rejected ───┘
    │     ▼▼
    │╭───────────╮
    ││ Cancelled │
    │╰─────┬─────╯
    │      │
    └──────┤
           ▼
         ╭───╮
         │ ● │
         ╰───╯
```

### state-parallel-media-player

**Media player with three parallel regions** (state) — Three regions separated by --, isolated duplicate names, composite frame styles, and stacking at 45 columns. Source: [state-parallel-media-player.mmd](../fixtures/eval/state-parallel-media-player.mmd)

- `lovely-mermaid@0.3.3`: 42×39 (cells: 1638, crossings: 0, bends: 0, warnings: 0; missing from reference: `Playing`)
- `Meruni`: 60×33 (cells: 1980, crossings: 0, bends: 0, legends: 0, warnings: 0); at 45 columns, reflows to 22×68

`lovely-mermaid@0.3.3` output:

```text
                   ╭───╮
                   │ ● │
                   ╰─┬─╯
                     │
                     ▼
                 ╭──────╮
                 │ Idle │
                 ╰───┬──╯
                     │
                     ▼open
┌ Active ────────────────────────────────┐
│   ┌─────────────┐   ┌─────────────────┐│
│   │   ╭───╮     │   │    ╭───╮        ││
│   │   │ ● │     │   │    │ ● │        ││
│   │   ╰─┬─╯     │   │    ╰─┬─╯        ││
│   │     │       │   │      │          ││
│   │     ▼       │   │      ▼          ││
│   │╭────────╮   │   │ ╭─────────╮     ││
│   ││ Stereo │   │   │ │ Visible │     ││
│   │╰────┬───╯   │   │ ╰────┬────╯     ││
│   │     │ ▲resum│   │      │          ││
│   │     ▼pause  │   │      ▼toggle_cc ││
│   │╭──────┴─╮   │   │ ╭────────╮      ││
│   ││ Paused │   │   │ │ Hidden │      ││
│   │╰────────╯   │   │ ╰────────╯      ││
│   └──────┬──────┘   └─────────────────┘│
│          │ ▲                           │
│          ▼m│                           │
│┌───────────┴──────┐                    │
││ ╭───────╮   ╭───╮│                    │
││ │ Muted │   │ ● ││                    │
││ ╰───────╯   ╰───╯│                    │
│└──────────────────┘                    │
└────────────────────┬───────────────────┘
                     │
                     ▼
                   ╭───╮
                   │ ● │
                   ╰───╯
```

`Meruni` output:

```text
                            ╭───╮
                            │ ● │
                            ╰─┬─╯
                              │
                              ▼
                          ╭──────╮
                          │ Idle │
                          ╰───┬──╯
                              │
                              ▼open
 ┌ Active ─────────────────────────────────────────────────┐
 │┌────────────────┐    ┌───────────┐   ┌─────────────────┐│
 ││    ╭───╮       │    │   ╭───╮   │   │    ╭───╮        ││
 ││    │ ● │       │    │   │ ● │   │   │    │ ● │        ││
 ││    ╰─┬─╯       │    │   ╰─┬─╯   │   │    ╰─┬─╯        ││
 ││      │         │    │     │     │   │      │          ││
 ││      ▼         │    │     ▼     │   │      ▼          ││
 ││ ╭─────────╮    │    │╭────────╮ │   │ ╭─────────╮     ││
 ││ │ Playing │    │    ││ Stereo │ │   │ │ Visible │     ││
 ││ ╰────┬────╯    │    │╰────┬───╯ │   │ ╰────┬────╯     ││
 ││      │ ▲resume │    │     │     │   │      │          ││
 ││      │ │       │    │     ▼mute │   │      ▼toggle_cc ││
 ││ pause▼ │       │    │ ╭───────╮ │   │ ╭────────╮      ││
 ││  ╭─────┴──╮    │    │ │ Muted │ │   │ │ Hidden │      ││
 ││  │ Paused │    │    │ ╰───────╯ │   │ ╰────────╯      ││
 ││  ╰────────╯    │    └───────────┘   └─────────────────┘│
 │└────────────────┘                                       │
 └────────────────────────────┬────────────────────────────┘
                              │
                              ▼
                            ╭───╮
                            │ ● │
                            ╰───╯
```

### class-compiler-ir

**Compiler front end with generic classes in nested namespaces** (class) — Nested namespaces and generics, stereotypes, fields, methods, multiplicities, node notes, and multi-target class styles. Source: [class-compiler-ir.mmd](../fixtures/eval/class-compiler-ir.mmd)

- `lovely-mermaid@0.3.3`: 70×28 (cells: 1960, crossings: 0, bends: 2, warnings: 0; missing from reference: `Front-end IR ownership model`, `Compiler / AST`, `Map<String,List<Expr>>`, `pure AST nodes`)
- `Meruni`: 69×33 (cells: 2277, crossings: 0, bends: 0, legends: 0, warnings: 0); at 80 columns, reflows to 69×33

`lovely-mermaid@0.3.3` output:

```text
 ┌───────────────────────────────┐  ┌────────────────────────────────┐
 │          «interface»          │  │            TypeEnv             │
 │            Parser             │  ├────────────────────────────────┤
 ├───────────────────────────────┤  │ +Map<String,List>Expr<> scopes │
 │ +parse(String src) List<Expr> │  ├────────────────────────────────┤
 └───────────────┬───────────────┘  │ +resolve(String key) Type      │
                 │1                 └────────────────◇───────────────┘
                 └─────────────────┬─────────────────┘1
                                   │builds
                                   ▼0..*
                      ┌─────────────────────────┐
                      │       «abstract»        │
                      │          Expr           │
                      ├─────────────────────────┤
                      │ +Span loc               │
                      ├─────────────────────────┤
                      │ +accept(Visitor v) void │
                      └────────────△────────────┘
                                   │
                                   │
                                   │extends
                            ┌─────────────┐
                            │ BinaryExpr  │
                            ├─────────────┤
                            │ +Op kind    │
                            │ +Expr left  │
                            │ +Expr right │
                            └─────────────┘
```

`Meruni` output:

```text
Front-end IR ownership model
┌───────────────────────────────┐  ┌────────────────────────────────┐
│           Compiler            │  │            Compiler            │
│          «interface»          │  │            TypeEnv             │
│            Parser             │  ├────────────────────────────────┤
├───────────────────────────────┤  │ +Map<String,List<Expr>> scopes │
│ +parse(String src) List<Expr> │  ├────────────────────────────────┤
└───────────────────────┬───────┘  │ +resolve(String key) Type      │
                        │ 1        └────────────────────────────────┘
                        │                 ◇ 1
                        │ builds          │ binds
                        ▼ 0..*            │ 0..*
                    ┌─────────────────────┴───┐
                    │     Compiler / AST      │
                    │       «abstract»        │
                    │          Expr           │
                    ├─────────────────────────┤
                    │ +Span loc               │
                    ├─────────────────────────┤
                    │ +accept(Visitor v) void │
                    ├─────────────────────────┤
                    │ pure AST nodes          │
                    └─────────────────────────┘
                                 △
                                 │ extends
                         ┌───────┴────────┐
                         │ Compiler / AST │
                         │   BinaryExpr   │
                         ├────────────────┤
                         │ +Op kind       │
                         │ +Expr left     │
                         │ +Expr right    │
                         └────────────────┘
```

### class-plugin-architecture-lr

**Horizontal plugin graph with cycles and bidirectional relationships** (class) — LR layout, two-way links, aggregation, composition, self-links, cyclic dependencies, and direction-aware multiplicities. Source: [class-plugin-architecture-lr.mmd](../fixtures/eval/class-plugin-architecture-lr.mmd)

- `lovely-mermaid@0.3.3`: 101×9 (cells: 909, crossings: 0, bends: 7, warnings: 1; missing from reference: `routes`)
- `Meruni`: 78×11 (cells: 858, crossings: 0, bends: 4, legends: 0, warnings: 0); at 100 columns, reflows to 78×11

`lovely-mermaid@0.3.3` output:

```text
┌──────────┐1
│ EventBus ├┐                                              loads    0..* ┌────────┐
└──────────┘╎notifies    1 ┌──────┐1owns    1 ┌──────────┐┌──────────────│ Plugin │
            └╌╌╌╌╌╌╌╌╌╌╌╌╌▶│ Host ◆───────────│ Registry ◇┘              └─────┬──┘
┌─────────┐                └──────┘           └──────────┘                    ▲│ ▲  0..1 depends 0..*
│ Sandbox │                                                                   │╰─╯
└────┬────┘                                                                   │
     │                                                                        │
     └────────────────────────────── 1 wraps 1 ───────────────────────────────┘
```

`Meruni` output:

```text
   ┌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌ notifies ╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌┐
   ▼ 1                                                                 ╎
┌──────┐ 1     1 ┌──────────┐ 1   0..* ┌─────────────┐                 ╎
│ Host │◆─ owns ─┤ Registry │◇─ loads ─┤             │                 ╎ 1
└──────┘         └──────────┘          │             │ 1        1 ┌────┴─────┐
                                       │   Plugin    │◄─ routes ─▶│ EventBus │
                 ┌─────────┐ 1       1 │             │            └──────────┘
                 │ Sandbox ├─ wraps ──▶│             │
                 └─────────┘           └┬────────────┘
                                        │ 0..1 0..* ▲
                                        └─ depends ─┘
```

### er-ecommerce-schema

**E-commerce schema with grouped tables and attribute comments** (er) — Nested ER groups with independent directions, composite PK/FK/UK keys, arrays, tab normalization, and wrapping at 80 columns. Source: [er-ecommerce-schema.mmd](../fixtures/eval/er-ecommerce-schema.mmd)

- `lovely-mermaid@0.3.3`: 106×17 (cells: 1802, crossings: 0, bends: 2, warnings: 4; missing from reference: `Identity Domain`, `Commerce Domain`, `primary email`, `ordered count`)
- `Meruni`: 104×35 (cells: 3640, crossings: 1, bends: 4, legends: 0, warnings: 0); at 80 columns, reflows to 54×39

`lovely-mermaid@0.3.3` output:

```text
 ┌─────────────────┐                             ┌───────────────┐
 │      USER       │                             │     ORDER     │
 ├─────────────────┤                   ┌─────┐   ├───────────────┤                           ┌──────────┐
 │ uuid id PK      │                   │ end │   │ uuid id PK    │                           │ Identity │
 │ string email UK │                   └─────┘   │ string status │                           └─────┬────┘
 │ string[] roles  │                             └───────┬───────┘                                 │1
 └────────┬────────┘                                     │1                                        │
          │1                                 ┌───────────┴───────────┐                             │
          │stores                            │contains               │settles                      │
          │*                                 │1..*                   │0..1                         │
 ┌─────────────────┐             ┌──────────────────────┐   ┌────────────────┐                     │places
 │     ADDRESS     │             │      LINE_ITEM       │   │    PAYMENT     │                     │*
 ├─────────────────┤             ├──────────────────────┤   ├────────────────┤               ┌──────────┐
 │ uuid id PK      │             │ uuid order_id PK, FK │   │ uuid id PK     │               │ Commerce │
 │ uuid user_id FK │             │ int qty              │   │ decimal amount │               └──────────┘
 │ string city     │             └──────────────────────┘   └────────────────┘
 └─────────────────┘
```

`Meruni` output:

```text
                                 ┌────────────────────────────────────┐
                                 │          Identity Domain           │
                                 │ ┌─────────────────────────────────┐│
                                 │ │              USER               ││
                                 │ ├─────────────────────────────────┤│
                                 │ │ uuid id PK "account id"         ││
                                 │ │ string email UK "primary email" ││
                                 │ │ string[] roles "RBAC scopes"    ││
                                 │ └────────────────┬────────────────┘│
                                 │                  │1                │
                                 │                  │stores           │
                                 │                  │*                │
                                 │         ┌────────┴────────┐        │
                                 │         │     ADDRESS     │        │
                                 │         ├─────────────────┤        │
                                 │         │ uuid id PK      │        │
                                 │         │ uuid user_id FK │        │
                                 │         │ string city     │        │
                                 │         └─────────────────┘        │
                                 └──────────────────┬─────────────────┘
                                                    │1
                                                    │places
                                                    │*
 ┌──────────────────────────────────────────────────┴──────────────────────────────────────────────────┐
 │                                           Commerce Domain                                           │
 │┌─────────────────────────────────┐  ┌─────────────────────────┐  ┌────────────────────────┐         │
 ││              ORDER              │  │        LINE_ITEM        │  │        PAYMENT         │         │
 │├─────────────────────────────────┤  ├─────────────────────────┤  ├────────────────────────┤         │
 ││ uuid id PK                      │  │ uuid order_id PK, FK    │  │ uuid id PK             │         │
 ││ string status "lifecycle state" │  │ int qty "ordered count" │  │ decimal amount "cents" │         │
 │└┬──┬─────────────────────────────┘  └┬────────────────────────┘  └┬───────────────────────┘         │
 │ │1 │1                                │1..*                        │0..1                             │
 │ └──╪─────────────────────────────────┘                            │                         contains│
 │    └──────────────────────────────────────────────────────────────┘                         settles │
 └─────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

### er-social-graph-cycles

**Social graph with quoted entities, cycles, and parallel relationships** (er) — Quoted names with spaces, entity decoding, aliases, textual cardinalities, self-links, cycles, and parallel relationships. Source: [er-social-graph-cycles.mmd](../fixtures/eval/er-social-graph-cycles.mmd)

- `lovely-mermaid@0.3.3`: 21×9 (cells: 189, crossings: 0, bends: 0, warnings: 3; missing from reference: `R&D Group`, `follows`, `joins`, `moderates`)
- `Meruni`: 38×25 (cells: 950, crossings: 6, bends: 10, legends: 0, warnings: 0); at 60 columns, reflows to 38×25

`lovely-mermaid@0.3.3` output:

```text
 ┌─────────────┐
 │ Core Member │
 └──────┬──────┘
        │1╎* mentions
        │publishes
        │*╎
  ┌───────┴───┐
  │ Feed Post │
  └───────────┘
```

`Meruni` output:

```text
┌─────────────┐ *  follows
│ Core Member ├──────────────┐
│             │ *            │
│             ├──────────────┘
│             │ 1..*  joins
│             ├────────────────┐
│             │ *              │
│             ├╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╪╌┐
│             │ 1  publishes   │ ╎
│             ├────────────────╪─╪─┐
│             │ *              │ ╎ │
│             ├╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╪╌╪╌╪╌┐
└─────────────┘                │ ╎ │ ╎
                               │ ╎ │ ╎
┌─────────────┐ *              │ ╎ │ ╎
│  R&D Group  ├────────────────┘ ╎ │ ╎
│             │ 1  moderates     ╎ │ ╎
│             ├╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌┘ │ ╎
└─────────────┘                    │ ╎
                                   │ ╎
┌─────────────┐ *                  │ ╎
│  Feed Post  ├────────────────────┘ ╎
│             │ *  mentions          ╎
│             ├╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌┘
└─────────────┘
```

### git-release-train

**Multi-branch release train with parent-specific cherry-picks** (gitgraph) — Custom mainBranchName, branch order, cross-merges, HIGHLIGHT/REVERSE, and cherry-pick parent. Source: [git-release-train.mmd](../fixtures/eval/git-release-train.mmd)

- `lovely-mermaid@0.3.3`: 47×9 (cells: 423, crossings: 0, bends: 5, warnings: 7; missing from reference: `trunk`, `v2.0.0`, `◉`, `⊗`)
- `Meruni`: 58×15 (cells: 870, crossings: 2, bends: 6, legends: 0, warnings: 0); at 80 columns, reflows to 58×15

`lovely-mermaid@0.3.3` output:

```text
  ●     ⟲ merge-hotfix (release/2.0) [backport]
  │   ● fix-auth (hotfix)
  │ ┌─┘
  │ ●   rank-tune (feat/search)
  │ ●   index-v1
  ├─┘
  ●     rc-prep [v2.0-rc1]
┌─┘
●       init (main)
```

`Meruni` output:

```text
●       ship-2.0 (trunk) [v2.0.0] ⇐ release/2.0
├───┐
│   ●   ⟲ merge-hotfix ← fix-auth (release/2.0) [backport]
●   │   merge-hotfix ⇐ hotfix
├───╪─┐
│   │ ⊗ fix-auth (hotfix)
├───╪─┘
●   │   merge-search ⇐ feat/search
├─┐ │
│ ◉ │   rank-tune (feat/search)
│ ● │   index-v1
│ │ ●   rc-prep [v2.0-rc1]
├─┘ │
├───┘
●       init
```

### timeline-product-roadmap

**Product roadmap with quoted delimiters** (timeline) — Title entity decoding, multiple sections, event continuations, quoted colons, semicolons and comment markers, and word wrapping at 32 columns. Source: [timeline-product-roadmap.mmd](../fixtures/eval/timeline-product-roadmap.mmd)

- `lovely-mermaid@0.3.3`: 50×11 (cells: 550, crossings: 0, bends: 0, warnings: 0; missing from reference: `R&D 2025-2026 Roadmap`, `10:30; sync %% raw`)
- `Meruni`: 37×16 (cells: 592, crossings: 0, bends: 0, legends: 0, warnings: 0); at 32 columns, reflows to 32×16

`lovely-mermaid@0.3.3` output:

```text
                   ── R&amp ──
D 2025-2026 Roadmap
基础架构
2025 Q1             ─ Unicode 17.0 grapheme width…
                    ─ zero dependency CLI
                    ─ "10
                    ─ 30; sync %% raw"
2025 Q3             ─ Multi-host bindings for C A…
生态交付
2026 Q1             ─ Mixed-axis cross-scope rout…
2026 Q2             ─ Narrow terminal reflow and …
```

`Meruni` output:

```text
     ── R&D 2025-2026 Roadmap ──
基础架构
2025 Q1 ─ Unicode 17.0 grapheme width
          engine
        ─ zero dependency CLI
        ─ 10:30; sync %% raw
2025 Q3 ─ Multi-host bindings for C
          ABI, Node-API, LuaJIT, and
          Lua 5.4
生态交付
2026 Q1 ─ Mixed-axis cross-scope
          routing and shared bus
          layout
2026 Q2 ─ Narrow terminal reflow and
          reference parity evaluation
          suite
```

### mindmap-system-architecture

**Five-level protocol stack with all mind map shapes** (mindmap) — Five indentation levels, all seven shapes including (((...))), intact parentheses and brackets, icon warnings, and node classes. Source: [mindmap-system-architecture.mmd](../fixtures/eval/mindmap-system-architecture.mmd)

- `lovely-mermaid@0.3.3`: 23×11 (cells: 253, crossings: 0, bends: 5, warnings: 0; missing from reference: `HTTP/3 (QUIC)`, `RFC [9114]`, `Canary Rollout (1% -> 100%)`)
- `Meruni`: 29×12 (cells: 348, crossings: 0, bends: 5, legends: 0, warnings: 1); at 32 columns, reflows to 29×12

`lovely-mermaid@0.3.3` output:

```text
(Edge Stack)
├── Transport Layer
│   ├── QUIC
│   ├── 9114
│   └── TLS 1.3
│       └── Mutual Auth
├── Runtime
│   ├── Zero-Copy
│   └── WASM Sandbox
└── Observability
    └── 1% -> 100%
```

`Meruni` output:

```text
Edge Stack
├── Transport Layer
│   ├── HTTP/3 (QUIC)
│   ├── RFC [9114]
│   └── TLS 1.3
│       └── Mutual Auth
├── Runtime
│   ├── Zero-Copy
│   └── WASM Sandbox
└── Observability
    └── Canary Rollout (1% ->
        100%)
```

### pie-latency-breakdown

**Long-tail latency shares with a tiny slice** (pie) — showData, a long title with entities, a nonzero tail of 0.05, zero values, long labels, and reflow at 44 columns. Source: [pie-latency-breakdown.mmd](../fixtures/eval/pie-latency-breakdown.mmd)

- `lovely-mermaid@0.3.3`: 60×7 (cells: 420, crossings: 0, bends: 0, warnings: 1; missing from reference: `P99 Latency & Tail Breakdown`)
- `Meruni`: 60×7 (cells: 420, crossings: 0, bends: 0, legends: 0, warnings: 0); at 44 columns, reflows to 44×7

`lovely-mermaid@0.3.3` output:

```text
                      P99 Latency &amp
Cache Hit (L1/L2 Memory)  █████████████▋░░░░░░  68%  (68.4)
DB Read Replica Query     ████▎░░░░░░░░░░░░░░░  22%  (21.55)
External RPC & Auth       █▉░░░░░░░░░░░░░░░░░░  10%  (9.5)
Timeout Retry Tail        ▏░░░░░░░░░░░░░░░░░░░   1%  (0.5)
Cold Start Spike          ▏░░░░░░░░░░░░░░░░░░░   0%  (0.05)
Dead Letter Dropped       ░░░░░░░░░░░░░░░░░░░░   0%  (0)
```

`Meruni` output:

```text
                P99 Latency & Tail Breakdown
Cache Hit (L1/L2 Memory)  █████████████▋░░░░░░  68%  (68.4)
DB Read Replica Query     ████▎░░░░░░░░░░░░░░░  22%  (21.55)
External RPC & Auth       █▉░░░░░░░░░░░░░░░░░░  10%  (9.5)
Timeout Retry Tail        ▏░░░░░░░░░░░░░░░░░░░   1%  (0.5)
Cold Start Spike          ▏░░░░░░░░░░░░░░░░░░░   0%  (0.05)
Dead Letter Dropped       ░░░░░░░░░░░░░░░░░░░░   0%  (0)
```

### gantt-release-schedule

**Quarterly platform release with dependencies and milestones** (gantt) — Multiple sections, done/active/crit/milestone states, multiple after dependencies, entity decoding, and compression at 56 columns. Source: [gantt-release-schedule.mmd](../fixtures/eval/gantt-release-schedule.mmd)

- `lovely-mermaid@0.3.3`: Unsupported diagram type (returned `null`)
- `Meruni`: 73×13 (cells: 949, crossings: 0, bends: 0, legends: 0, warnings: 0); at 56 columns, reflows to 56×13

`Meruni` output:

```text
                     Q2 Platform Release & Migration
                     2026-04-01                            2026-04-27
                     ├──────────────────────────────────────────────┤
Planning
RFC & Architecture   ▒▒▒▒▒▒▒▒▒░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░ 5d
Security Review      ░░░░░░░░░███████░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░ 4d
Implementation
Core Router Engine   ░░░░░░░░░░░░░░░░▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓░░░░░░░░░░ 12d
Multi-host Bindings  ░░░░░░░░░░░░░░░░███████████████░░░░░░░░░░░░░░░░░ 8d
ANSI & CLI Polish    ░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░█████████░░░░░░░░ 5d
Launch
GA Freeze            ░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░◆░░░░░░░ 0d
Production Rollout   ░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░▓▓▓▓▓▓▓▓ 4d
```

### xychart-throughput-latency

**Monthly throughput and latency with bars and lines** (xychart) — xychart-beta overlays, eighth-cell blocks, Y ticks, a categorical X axis, and title entities. Source: [xychart-throughput-latency.mmd](../fixtures/eval/xychart-throughput-latency.mmd)

- `lovely-mermaid@0.3.3`: Unsupported diagram type (returned `null`)
- `Meruni`: 38×15 (cells: 570, crossings: 0, bends: 0, legends: 0, warnings: 0); at 42 columns, reflows to 38×15

`Meruni` output:

```text
    Monthly Throughput & P99 Trend
Requests (k/s)
100 ┤                              ▃▃
    │                          ▅▅ ╱●█
    │                      ▇▇ ╱●█╱ ██
    │                  ▆▆ ╱●█╱ ██  ██
    │             ╱●▄──●█╱ ██  ██  ██
 50 ┤         ╱●▆╱ ██  ██  ██  ██  ██
    │     ╱●▅╱ ██  ██  ██  ██  ██  ██
    │  ●▂╱ ██  ██  ██  ██  ██  ██  ██
    │  ██  ██  ██  ██  ██  ██  ██  ██
  0 ┤  ██  ██  ██  ██  ██  ██  ██  ██
    └──┴───┴───┴───┴───┴───┴───┴───┴──
      Jan Feb Mar Apr May Jun Jul Aug
                   Month
```
