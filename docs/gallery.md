# Meruni diagram gallery

These diagrams and color spans come from CLI output. Each example links to runnable Mermaid source.

## Single-edge flowchart · 27 columns

[Mermaid source](../fixtures/request.mmd)

```text
┌────────┐ 请求  ┌────────┐
│ 客户端 ├──────▶│ 服务端 │
└────────┘       └────────┘
```

## Single-edge flowchart (narrow viewport) · 26 columns

[Mermaid source](../fixtures/request.mmd)

```text
┌────────┐ 请求 ┌────────┐
│ 客户端 ├─────▶│ 服务端 │
└────────┘      └────────┘
```

## Branching flowchart · 27 columns

[Mermaid source](../fixtures/branch.mmd)

```text
           请求  ┌────────┐
          ┌─────▶│ 服务端 │
┌────────┐│      └────────┘
│ 客户端 ├┤
└────────┘│命中  ┌──────┐
          └─────▶│ 缓存 │
                 └──────┘
```

## Sequence diagram · 21 columns

[Mermaid source](../fixtures/sequence.mmd)

```text
┌────────┐ ┌────────┐
│ 客户端 │ │ 服务端 │
└────┬───┘ └────┬───┘
     │          │
     │ 发起请求 │
     ├─────────▶│
     │          │
     │ 返回结果 │
     │◄╌╌╌╌╌╌╌╌╌┤
     │          │
┌────┴───┐ ┌────┴───┐
│ 客户端 │ │ 服务端 │
└────────┘ └────────┘
```

## Pie chart (proportional bars) · 37 columns

[Mermaid source](../fixtures/pie.mmd)

```text
              请求分布
命中  █████████████░░░░░░░  65%  (65)
回源  █████░░░░░░░░░░░░░░░  25%  (25)
错误  ██░░░░░░░░░░░░░░░░░░  10%  (10)
```

## State diagram · 9 columns

[Mermaid source](../fixtures/state.mmd)

```text
  ╭───╮
  │ ● │
  ╰─┬─╯
    │
    ▼
╭──────╮
│ 空闲 │
╰───┬──╯
    │
    ▼启动
╭──────╮
│ 运行 │
╰───┬──╯
    │
    ▼
  ╭───╮
  │ ● │
  ╰───╯
```

## Class diagram · 16 columns

[Mermaid source](../fixtures/class.mmd)

```text
┌──────────────┐
│    Animal    │
├──────────────┤
│ +String name │
├──────────────┤
│ +speak()     │
└───────△──────┘
        │
        │
  ┌──────────┐
  │   Dog    │
  ├──────────┤
  │ +int age │
  ├──────────┤
  │ +bark()  │
  └──────────┘
```

## Entity relationship diagram · 32 columns

[Mermaid source](../fixtures/er.mmd)

```text
 ┌─────────────────────────────┐
 │          CUSTOMER           │
 ├─────────────────────────────┤
 │ int id PK                   │
 │ string name "customer name" │
 └──────────────┬──────────────┘
                │1
                │places
                │*
          ┌─────┴─────┐
          │   ORDER   │
          ├───────────┤
          │ int id PK │
          └───────────┘
```

## Mind map · 12 columns

[Mermaid source](../fixtures/mindmap.mmd)

```text
项目
├── 算法
│   └── 模型
└── 交付
    └── 验收
```

## Timeline · 14 columns

[Mermaid source](../fixtures/timeline.mmd)

```text
── 发布计划 ──
准备
2025 ─ 基础库
     ─ CLI
     ─ 样例
发布
2026 ─ 插件
```

## Git graph · 41 columns

[Mermaid source](../fixtures/gitgraph.mmd)

```text
●     merge-feature (main) [v1] ⇐ feature
├─┐
● │   merge-docs ⇐ docs
├─╪─┐
│ │ ● guide (docs)
│ ● │ parser (feature) [beta]
├─╪─┘
├─┘
●     init
```

## Flowchart · Conditional branches and joins · 21 columns

[Mermaid source](../fixtures/flow-merge.mmd)

```text
      ╭──────────╮
      │ 收到请求 │
      ╰────┬─────╯
           │
           │
           ▼
      ╔══════════╗
      ║ 缓存命中 ║
      ╚════╤╤════╝
           │╎未命中
      命中 │╎
     ┌─────┘└╌╌╌┐
     ▼          ▼
 ┌────────┐  ┌──────┐
 │ 读缓存 │  │ 回源 │
 └───┬────┘  └──┬───┘
     │          │
     │          │
     └────┐┌────┘
          ▼▼
     ╭──────────╮
     │ 返回结果 │
     ╰──────────╯
```

## Flowchart · Right-to-left chain · 55 columns

[Mermaid source](../fixtures/flow-chain.mmd)

```text
 ┌─────────┐    ┌───────┐    ┌───────────┐    ┌───────┐
 │ Archive ├────┤ Store │◄───┤ Normalize │◄───┤ Fetch │
 └─────────┘    └───────┘    └───────────┘    └───────┘
```

## Sequence · Implicit participants · 29 columns

[Mermaid source](../fixtures/sequence-implicit.mmd)

```text
┌─────────┐ ┌─────┐ ┌───────┐
│ Browser │ │ API │ │ Cache │
└────┬────┘ └──┬──┘ └───┬───┘
     │         │        │
     │  请求   │        │
     ├────────▶│        │
     │         │        │
     │         │  查询  │
     │         ├───────▶│
     │         │        │
     │         │  命中  │
     │         │◄╌╌╌╌╌╌╌┤
     │         │        │
     │  返回   │        │
     │◄╌╌╌╌╌╌╌╌┤        │
     │         │        │
┌────┴────┐ ┌──┴──┐ ┌───┴───┐
│ Browser │ │ API │ │ Cache │
└─────────┘ └─────┘ └───────┘
```

## Flowchart · Back edge · 39 columns

[Mermaid source](../fixtures/flow-feedback.mmd)

```text
    ╭──────╮       ╔══════╗    ╭──────╮
    │      ├──────▶║      ╟───▶│ 完成 │
    │ 起点 │◄──────╢ 校验 ║    ╰──────╯
    ╰──────╯ 退回  ╚══════╝
```

## Shared syntax · Front matter title · 8 columns

[Mermaid source](../fixtures/frontmatter.mmd)

```text
接口地图

入口
├── 请求
└── 返回
```

## ER · Branching relationships · 34 columns

[Mermaid source](../fixtures/er-network.mmd)

```text
┌───────────┐ 1  places
│  ACCOUNT  ├──────────────┐
│           │ 1  owns      │
│           ├╌╌╌╌╌╌╌╌╌╌╌╌╌╌╪╌┐
└───────────┘              │ ╎
                           │ ╎
┌───────────┐ *            │ ╎
│   ORDER   ├──────────────┘ ╎
│           │ *  billed-to   ╎
│           ├────────────────╪─┐
└───────────┘                ╎ │
                             ╎ │
┌───────────┐ 0..1           ╎ │
│  PROFILE  ├╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌┘ │
│           │ 1                │
│           ├──────────────────┘
└───────────┘


┌───────────┐ 1  covers
│  REGION   ├────────────────────┐
└───────────┘                    │
                                 │
┌───────────┐ 1..*               │
│  OFFICE   ├────────────────────┘
└───────────┘


┌───────────┐
│ AUDIT_LOG │
└───────────┘
```

## ER · Cyclic relationships · 28 columns

[Mermaid source](../fixtures/er-cycles.mmd)

```text
┌──────┐ 1  subteams
│ TEAM ├─────────────┐
│      │ *           │
│      ├─────────────┘
│      │ 1  members
│      ├───────────────┐
│      │ 1             │
│      ├╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╪╌┐
│      │ *             │ ╎
│      ├───────────────╪─╪─┐
└──────┘               │ ╎ │
                       │ ╎ │
┌──────┐ 1..*          │ ╎ │
│ USER ├───────────────┘ ╎ │
│      │ 0..1  venue     ╎ │
│      ├╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌┘ │
│      │ *  watches        │
│      ├───────────────────┘
└──────┘
```

## State · Composite states · 12 columns

[Mermaid source](../fixtures/state-composite.mmd)

```text
    ╭───╮
    │ ● │
    ╰─┬─╯
      │
      ▼
 ┌ Active ─┐
 │  ╭───╮  │
 │  │ ● │  │
 │  ╰─┬─╯  │
 │    │    │
 │    ▼    │
 │╭──────╮ │
 ││ Idle │ │
 │╰───┬──╯ │
 │    │    │
 │    ▼run │
 │╭──────╮ │
 ││ Work │ │
 │╰───┬──╯ │
 │    │    │
 │    ▼    │
 │  ╭───╮  │
 │  │ ● │  │
 │  ╰───╯  │
 └────┬────┘
      │
      ▼
    ╭───╮
    │ ● │
    ╰───╯
```

## State · Reverse layout · 36 columns

[Mermaid source](../fixtures/state-reverse.mmd)

```text
╭──────╮  finish ╭─────╮  中文 ╭───╮
│ Done │◄────────┤ BBB │◄──────┤ A │
╰──────╯         ╰─────╯       ╰───╯
```

## Sequence · Control fragments and self-messages · 31 columns

[Mermaid source](../fixtures/sequence-control.mmd)

```text
    ┌────────┐ ┌────────┐
    │ Client │ │ Server │
    └────┬───┘ └────┬───┘
         │          │
         │  hello   │
         ├─────────▶│
         │          │
── alt ok ─────────────────────
         │          │
      ┌──────────────┐
      │     你好     │
      └──────────────┘
         │          │
── loop retry ─────────────────
         │          │
         │          ├──╮
         │          │  │ check
         │          │◄─╯
         │          │
── end ────────────────────────
         │          │
── else error ─────────────────
         │          │
┌──────┐ │          │
│ 外侧 │ │          │
└──────┘ │          │
         │          │
         │          │ ┌──────┐
         │          │ │ 结束 │
         │          │ └──────┘
         │          │
         │   fail   │
         │×╌╌╌╌╌╌╌╌╌┤
         │          │
── end ────────────────────────
         │          │
── opt finish ─────────────────
         │          │
     ┌───────┐      │
     │ final │      │
     └───────┘      │
         │          │
── end ────────────────────────
         │          │
    ┌────┴───┐ ┌────┴───┐
    │ Client │ │ Server │
    └────────┘ └────────┘
```

## Sequence · Activation and numbering · 32 columns

[Mermaid source](../fixtures/sequence-activation.mmd)

```text
┌────────┐    ┌────────┐
│ Client │    │ Server │
└────┬───┘    └────┬───┘
     │             │
     │  1. begin   │
     ├────────────▶║
     │             ║
     │             ╟──╮
     │             ║  │ 2. check
     │             ║(─╯
     │             ║
     │   3. done   ║
     │◄╌╌╌╌╌╌╌╌╌╌╌╌╢
     │             │
     │     4.      │
     ╟────────────>│
     ║             │
     ║5. "<final>" │
     ╟╌╌╌╌╌╌╌╌╌╌╌╌×│
     │             │
┌────┴───┐    ┌────┴───┐
│ Client │    │ Server │
└────────┘    └────────┘
```

## Sequence · Notes · 13 columns

[Mermaid source](../fixtures/sequence-note-only.mmd)

```text
┌────────┐
│ Client │
└────┬───┘
     │
┌───────────┐
│ note only │
└───────────┘
     │
┌────┴───┐
│ Client │
└────────┘
```

## Pie · Zero and tiny shares · 43 columns

[Mermaid source](../fixtures/pie-fractions.mmd)

```text
                 请求分布
无流量    ░░░░░░░░░░░░░░░░░░░░   0%  (0)
小流量    ▏░░░░░░░░░░░░░░░░░░░   0%  (0.1)
常规流量  ████████████████████ 100%  (99.9)
```

## Git graph · Multiple statements per line · 25 columns

[Mermaid source](../fixtures/git-inline.mmd)

```text
  ● two (feat)
┌─┘
●   one;%% literal (main)
```

## Timeline · Inline title and events · 11 columns

[Mermaid source](../fixtures/timeline-inline.mmd)

```text
── Plan ──
2026 ─ Ship
```

## Class · Multiplicities at both ends · 12 columns

[Mermaid source](../fixtures/class-cardinalities.mmd)

```text
  ┌──────┐
  │ 读者 │
  └───┬──┘
      │1
      │查找
      ▼0..*
┌──────────┐
│ Shelf<T> │
└─────◆────┘
      │*
      │收录
      │1..*
  ┌───┴──┐
  │ Book │
  └──────┘
```

## Class · Reverse layout and multiplicities · 63 columns

[Mermaid source](../fixtures/class-cardinalities-rl.mmd)

```text
┌─────────┐0..1  holds   n┌────────┐*  implements   1┌────────┐
│ Session │◄──────────────┤ Client ├╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌▷ Reader │
└─────────┘               └────────┘                 └────────┘
```

## Flowchart · Nested subgraphs · 12 columns

[Mermaid source](../fixtures/flow-subgraph-nested.mmd)

```text
┌ Outer ───┐
│ ┌ Inner ┐│
│ │ ┌───┐ ││
│ │ │ A │ ││
│ │ └───┘ ││
│ └───────┘│
└──────────┘
```

## Flowchart · Subgraph frames as endpoints · 32 columns

[Mermaid source](../fixtures/flow-subgraph-links.mmd)

```text
            ┌───────┐
            │ Start │
            └───┬───┘
                │
                │
                │
                │
                │
                ▼
 ┌─────────────────────────────┐
 │ 发布组                      │
 │ ┌ 构建组 ──┐                │
 │ │ ┌───────┐│                │
 │ │ │ Build ││                │
 │ │ └───┬───┘│                │
 │ │     │    │                │
 │ │     │    │ 打包 ┌────────┐│
 │ │     │    ├─────▶│ Bundle ││
 │ │     │    │      └────────┘│
 │ │     │    │                │
 │ │     ▼    │                │
 │ │  ┌─────┐ │                │
 │ │  │ END │ │                │
 │ │  └─────┘ │                │
 │ └──────────┘                │
 └──────────────┬──────────────┘
                │
                │
                │
                │
               ┌┘
               ▼
            ┌──────┐
            │ Done │
            └──────┘
```

## Class · Styles and links · 6 columns

[Mermaid source](../fixtures/class-metadata.mmd)

```text
 ┌───┐
 │ A │
 └─┬─┘
   │
   ▼
 ┌───┐
 │ B │
 └───┘
```

## Flowchart · Styles and links · 22 columns

[Mermaid source](../fixtures/flow-metadata.mmd)

```text
 ┌────────┐      ┌───┐
 │ 客户端 ├─────▶│ B │
 └────────┘      └───┘
```

## Class · Complex relationships · 37 columns

[Mermaid source](../fixtures/class-complex-topology.mmd)

```text
┌───────────────┐ s1  owns
│  Work.Model   ├◆────────────┐
│     Owner     │ s2  refresh │
├───────────────┼╌╌╌╌╌╌╌╌╌╌╌╌╌╪┐
│ +name: String │ t5          │╎
├───────────────┼◄────────────╪╪──┐
│ +read()       │ s6  clones  │╎  │
│               ├─────────────╪╪──╪┐
│               │ t6          │╎  ││
│               ├─────────────╪╪──╪┘
└───────────────┘             │╎  │
                              │╎  │
┌───────────────┐ t1          │╎  │
│  Work.Model   ├─────────────┘╎  │
│     Book      │ s3  writes   ╎  │
│               ├──────────────╪┐ │
│               │ s7  audits   ╎│ │
│               ├──────────────╪╪─╪─┐
└───────────────┘              ╎│ │ │
                               ╎│ │ │
┌───────────────┐ t2           ╎│ │ │
│  Work.Model   ├◁╌╌╌╌╌╌╌╌╌╌╌╌╌┘│ │ │
│     Cache     │ s4  reads     │ │ │
│               ├◇──────────────╪┐│ │
└───────────────┘               │││ │
                                │││ │
┌───────────────┐ t3            │││ │
│  Work.Model   ├◄──────────────┘││ │
│  «interface»  │ t4             ││ │
│     Store     ├────────────────┘│ │
│               │ s5  returns     │ │
│               ├─────────────────┘ │
│               │ t7                │
│               ├◄──────────────────┘
└───────────────┘
```

## Class · Namespaces · 12 columns

[Mermaid source](../fixtures/class-namespace.mmd)

```text
 ┌─────────┐
 │ Example │
 │    A    │
 └────┬────┘
      │
      ▼
 ┌─────────┐
 │ Example │
 │    B    │
 └─────────┘
```

## Class · Bidirectional relationships · 17 columns

[Mermaid source](../fixtures/class-bidirectional.mmd)

```text
┌───┐ inherits
│ A ├◁─────────┐
│   │          │
│   ├◄─────────╪┐
└───┘          ││
               ││
┌───┐          ││
│ B ├──────────┘│
│   │ calls     │
│   ├───────────┘
└───┘
```

## State · Parallel regions · 50 columns

[Mermaid source](../fixtures/state-parallel.mmd)

```text
                       ╭───╮
                       │ ● │
                       ╰─┬─╯
                         │
                         ▼
 ┌ Active ───────────────────────────────────────┐
 │ ┌───────────────┐  ┌──────────┐               │
 │ │    ╭───╮      │  │   ╭───╮  │               │
 │ │    │ ● │      │  │   │ ● │  │               │
 │ │    ╰─┬─╯      │  │   ╰─┬─╯  │               │
 │ │      │        │  │     │    │               │
 │ │      ▼        │  │     ▼    │   ┌──────────┐│
 │ │ ╭─────────╮   │  │ ╭───────╮│   │╭────────╮││
 │ │ │ Waiting │   │  │ │ Quiet ││   ││ Health │││
 │ │ ╰────┬────╯   │  │ ╰───┬───╯│   │╰────────╯││
 │ │      │        │  │     │    │   └──────────┘│
 │ │      ▼request │  │     ▼log │               │
 │ │ ╭─────────╮   │  │ ╭───────╮│               │
 │ │ │ Serving │   │  │ │ Audit ││               │
 │ │ ╰─────────╯   │  │ ╰───────╯│               │
 │ └───────────────┘  └──────────┘               │
 └───────────────────────┬───────────────────────┘
                         │
                         ▼
                       ╭───╮
                       │ ● │
                       ╰───╯
```

## State · Horizontal parallel regions · 41 columns

[Mermaid source](../fixtures/state-parallel-lr.mmd)

```text
         ┌ Active ─────────────┐
         │┌──────────────────┐ │
         ││                  │ │
         ││╭───╮    ╭───────╮│ │
         │││ ● ├───▶│ Store ││ │
         ││╰───╯    ╰───────╯│ │
╭───╮    │└──────────────────┘ │    ╭───╮
│ ● ├───▶│                     ├───▶│ ● │
╰───╯    │┌───────────────────┐│    ╰───╯
         ││                   ││
         ││╭───╮    ╭────────╮││
         │││ ● ├───▶│ Worker │││
         ││╰───╯    ╰────────╯││
         │└───────────────────┘│
         └─────────────────────┘
```

## Git graph · Label cleanup · 29 columns

[Mermaid source](../fixtures/gitgraph-labels.mmd)

```text
⊗   (main) [ship] ⇐ 发布 分支
├─┐
│ ◉ new 中 (发布 分支) []
├─┘
●   <A> B [v&2]
```

## Mind map · Labels and tab indentation · 27 columns

[Mermaid source](../fixtures/mindmap-labels.mmd)

```text
Project & plan
├── A < B
├── abcdefghijklmno中文中文
│   字moretext
├── Build snake_case
└── a literal and line
```

## Flowchart · Internal nodes across subgraphs · 16 columns

[Mermaid source](../fixtures/flow-subgraph-member-cross.mmd)

```text
┌ Outer ────┐
│┌ Inner ──┐│
││┌───────┐││
│││ Build │││
││└───┬───┘││
││    │    ││
││    ▼    ││
││┌───────┐││
│││ Check │││
││└───┬───┘││
││    │    ││
│└────╪────┘│
│     │     │
└─────╪─────┘
      │completed
      ▼
   ┌──────┐
   │ Ship │
   └──────┘
```

## Flowchart · Edges between sibling subgraphs · 41 columns

[Mermaid source](../fixtures/flow-subgraph-sibling-cross.mmd)

```text
┌ Left ─────┐  ┌ Right ─────────────────┐
│┌────────┐ │  │ ┌───────────┐  ┌──────┐│
││ Source ├╌╪╌╌╪▶│ Receiving ├─▶│ Sink ││
│└────────┘ │  │ └───────────┘  └──┬───┘│
│    ▲      │  │                   │    │
└────╪──────┘  └───────────────────╪────┘
     └───────── response ──────────┘
1. Source > Receiving: material
```

## Class · Link ownership for identical names · 8 columns

[Mermaid source](../fixtures/class-metadata-duplicate.mmd)

```text
┌──────┐
│ Same │
└───┬──┘
    │
    ▼
┌──────┐
│ Same │
└──────┘
```

## Pie · Labels and display width · 57 columns

[Mermaid source](../fixtures/pie-label-cleanup.mmd)

```text
A: & 热门                  ██████▋░░░░░░░░░░░░░  33%  (1)
abcdefghijklmnopqrstuvwxy  █████████████▍░░░░░░  67%  (2)
```

## Timeline · Entity decoding and label width · 35 columns

[Mermaid source](../fixtures/timeline-label-cleanup.mmd)

```text
           ── Release ──
B & C
2026 ─ <Ship>
2027 ─ abcdefghijklmnopqrstuvwxyz12
       345
```

## Class · Inline members · 28 columns

[Mermaid source](../fixtures/class-syntax-inline-body.mmd)

```text
┌──────────────────────────┐
│           Repo           │
├──────────────────────────┤
│ +name: String            │
├──────────────────────────┤
│ +open(id: int) Result<T> │
└─────────────┬────────────┘
              │
              ▼uses
          ┌───────┐
          │ Other │
          └───────┘
```

## Class · Generic aliases and annotations · 16 columns

[Mermaid source](../fixtures/class-syntax-annotation.mmd)

```text
 ┌─────────────┐
 │ «interface» │
 │  Cache<T>   │
 └─────────────┘
```

## Class · Display labels · 18 columns

[Mermaid source](../fixtures/class-syntax-label.mmd)

```text
 ┌──────────────┐
 │ API & worker │
 └───────┬──────┘
         │
         ▼lookup
 ┌───────────────┐
 │ Logical store │
 └───────────────┘
```

## Class · Generic names and members · 22 columns

[Mermaid source](../fixtures/class-syntax-generics.mmd)

```text
┌────────────────────┐
│   io.Source<K,V>   │
├────────────────────┤
│ +Map<K,V> lookup   │
├────────────────────┤
│ +read() List<Item> │
└──────────┬─────────┘
           │
           ▼stores
    ┌─────────────┐
    │ Type<T[][]> │
    └─────────────┘
```

## Flowchart · Mermaid v2 node shapes · 14 columns

[Mermaid source](../fixtures/flow-v2-shapes.mmd)

```text
╭────────────╮
│ 库存, 北京 │
╰────────────╯

╔═══════╗
║ 批准} ║
╚═══════╝

┌──────┐
│ 回执 │
└──────┘
```

## Flowchart · Thick lines with circle and cross endpoints · 23 columns

[Mermaid source](../fixtures/flow-v2-links.mmd)

```text
╔══════╗ 确认  ╭──────╮
║ 审核 o━━━━━━×│ 存储 │
╚══════╝       ╰──────╯
```

## Flowchart · Mixed directions across frames · 23 columns

[Mermaid source](../fixtures/flow-subgraph-mixed-axis.mmd)

```text
┌ 构建 ─────────────┐
│                   │
│┌──────┐  ┌───────┐│
││ Read ├─▶│ Check ││
│└──────┘  └───┬───┘│
│              ╎    │
│              ╎    │
└──────────────╪────┘
               ╎
               ╎checked
               ╎
    ┌ Report ──╪┐
    │     ┌╌╌╌╌┘│
    │     ▼     │
    │ ┌───────┐ │
    │ │ Write │ │
    │ └───┬───┘ │
    │     │     │
    │     ▼     │
    │  ┌──────┐ │
    │  │ Done │ │
    │  └──────┘ │
    └───────────┘
```

## Flowchart · Nested directions and feedback edges · 53 columns

[Mermaid source](../fixtures/flow-subgraph-mixed-nested.mmd)

```text
           ┌ Area ──────────────────────┐
           │                            │
           │ ┌ Route ─────────────────┐ │
┌───────┐  │ │ ┌───────┐  ┌──────────┐│ │
│ Start ├──╪─╪▶│ Parse ├─▶│ Validate ││ │
└───────┘  │ │ └───────┘  └────┬┬────┘│ │
    ▲      │ │                 ││     │ │
    │      │ └─────────────────╪╪─────┘ │
    └──────╪──── feedback ─────┼┘       │
           │                   ▼        │
           │              ┌──────────┐  │  ┌────────┐
           │              │ Finalize ├──╪─▶│ Finish │
           │              └──────────┘  │  └────────┘
           │                            │
           └────────────────────────────┘
```

## Flowchart · Multiple endpoints and chains · 36 columns

[Mermaid source](../fixtures/flow-multi-endpoints.mmd)

```text
 ┌───────┐  x & y ┌───┐
 │       ├───────▶│   ├─┐
 │ a & b ├─┐┌────▶│ C │ │
 └───────┘┌╪┘     └───┘ │   ┌──────┐
          ││            └──▶│      │
          ││x & y       ┌──▶│ Echo │
  ╭─────╮ ││      ┌───┐ │   └──────┘
  │     ├─┘└─────▶│   ├─┘
  │ bee ├─ x & y ▶│ D │
  ╰─────╯         └───┘
3. bee → C: x & y
```

## Flowchart · Multiple endpoints across subgraphs · 13 columns

[Mermaid source](../fixtures/flow-multi-scoped.mmd)

```text
┌ Box ──────┐
│   ┌────┐  │
│   │ In │  │
│   └─┬──┘  │
│  ┌──┴──┐  │
│  ▼     ▼  │
│┌───┐ ┌───┐│
││ X │ │ Y ││
│└─┬─┘ └─┬─┘│
│  │     │  │
└──╪─────╪──┘
   └──┬──┘
      ▼
   ┌─────┐
   │ Out │
   └─────┘
```

## Flowchart · Multiple endpoints and hyphenated style targets · 32 columns

[Mermaid source](../fixtures/flow-multi-styled.mmd)

```text
 ┌─────────────┐
 │ source-node ├┐
 └─────────────┘│   ┌──────────┐
                ├──▶│ end-node │
    ┌───────┐   │   └──────────┘
    │ other ├───┘
    └───────┘
```

## Class · Chinese and dotted identifiers with styles · 26 columns

[Mermaid source](../fixtures/class-metadata-identifiers.mmd)

```text
 ┌──────┐   ┌────────────┐
 │ 服务 │   │ alpha.beta │
 └──────┘   └────────────┘
```

## Flowchart · Many-to-many crossings with circle and cross endpoints · 23 columns

[Mermaid source](../fixtures/flow-multi-dense.mmd)

```text
    ┌───┐         ┌───┐
    │   o────────×│   │
    │ A │         │ C │
    │   o────┐┌──×│   │
    └───┘    ││   └───┘
             ││
             ││
             ││
    ┌───┐   ┌╪┘   ┌───┐
    │   o───┘└───×│   │
    │ B │         │ D │
    │   o────────×│   │
    └───┘         └───┘
```

## Flowchart · 16 independent edges between two sets of four · 29 columns

[Mermaid source](../fixtures/flow-multi-4x4.mmd)

```text
                        ┌───┐
┌───┐                ┌─▶│   │
│   ├────────────────┘  │   │
│   │          ┌───────▶│   │
│   ├─────────┐│        │ W │
│ A │         ││┌──────▶│   │
│   ├────────┐│││       │   │
│   │        ││││ ┌────▶│   │
│   ├───────┐││││ │     └───┘
└───┘       │││││ │
            │││││ │
            │││││ │
            │││││ │     ┌───┐
┌───┐       ││└╪╪─╪────▶│   │
│   ├───────╪╪─┘│ │     │   │
│   │      ┌╪╪──╪─╪────▶│   │
│   ├──────┘││  │ │     │ X │
│ B │       ││  │┌╪────▶│   │
│   ├─────┐ ││  │││     │   │
│   │     │ ││  │││┌───▶│   │
│   ├────┐│ ││  ││││    └───┘
└───┘    ││ ││  ││││
         ││ ││  ││││
         ││ ││  ││││
         ││ ││  ││││    ┌───┐
┌───┐    ││ │└──╪╪╪╪───▶│   │
│   ├────╪╪─╪───┘│││    │   │
│   │    │└─╪────╪╪╪───▶│   │
│   ├────╪──╪────┘││    │ Y │
│ C │   ┌╪──╪─────╪╪───▶│   │
│   ├───┘│  │     ││    │   │
│   │    │  │     ││┌──▶│   │
│   ├──┐ │  │     │││   └───┘
└───┘  │ │  │     │││
       │ │  │     │││
       │ │  │     │││
       │ │  │     │││   ┌───┐
┌───┐  │ │  └─────╪╪╪──▶│   │
│   ├──╪─╪────────┘││   │   │
│   │  │ └─────────╪╪──▶│   │
│   ├──╪───────────┘│   │ Z │
│ D │  └────────────╪──▶│   │
│   ├───────────────┘   │   │
│   │ ┌────────────────▶│   │
│   ├─┘                 └───┘
└───┘
```

## State · Node styles and aliases · 12 columns

[Mermaid source](../fixtures/state-metadata.mmd)

```text
 ╭─────────╮
 │ Loading │
 ╰────┬────╯
      │
      ▼
  ╭──────╮
  │ Done │
  ╰──────╯
```

## State · Node styles in parallel regions · 38 columns

[Mermaid source](../fixtures/state-metadata-nested.mmd)

```text
                 ╭───╮
                 │ ● │
                 ╰─┬─╯
                   │
                   ▼
┌ Work ──────────────────────────────┐
│ ┌───────────────────────┐  ┌──────┐│
│ │╭────────────╮         │  │ ╭───╮││
│ ││ Start here │         │  │ │ C │││
│ │╰──────┬─────╯         │  │ ╰─┬─╯││
│ │       │               │  │   │  ││
│ │       ▼keep:::literal │  │   ▼  ││
│ │     ╭───╮             │  │ ╭───╮││
│ │     │ B │             │  │ │ D │││
│ │     ╰───╯             │  │ ╰───╯││
│ └───────────────────────┘  └──────┘│
└────────────────────────────────────┘
```

## State · Entering an internal state and returning · 21 columns

[Mermaid source](../fixtures/state-cross-scopes.mmd)

```text
  ┌ Work ┐
  │╭───╮ │
  ││ A │◄╪─┐
  │╰─┬─╯ │ │
  │  │   │ │
  │  ▼   │ │
  │╭───╮ │ │
  ││ B │ │ │
  │╰─┬─╯ │ │
  │  │   │ │
  └──╪───┘ │
     │     │
     ▼     │
╭─────────╮│
│ Outside ├┘
╰─────────╯
1. A > B: run
2. Outside > A: enter
3. B > Outside: leave
```

## State · Mixed directions across frames and styled nodes · 25 columns

[Mermaid source](../fixtures/state-cross-mixed.mmd)

```text
         ╭───╮
         │ ● │
         ╰─┬─╯
           │
           ▼
┌ Work ───────────────┐
│╭────────────╮  ╭───╮│
││ Start here ├─▶│ B ││
│╰────────────╯  ╰─┬─╯│
│                  │  │
└──────────────────╪──┘
                   │leave
                   ▼
              ╭─────────╮
              │ Outside │
              ╰─────────╯
```

## State · Multiple descriptions for one state · 22 columns

[Mermaid source](../fixtures/state-descriptions.mmd)

```text
 ╭───────────────────╮
 │ Queueing Retrying │
 ╰─────────┬─────────╯
           │
           ▼
         ╭───╮
         │ B │
         ╰───╯
```

## ER · Arrays, composite keys, and relationship text · 30 columns

[Mermaid source](../fixtures/er-encoded-attributes.mmd)

```text
 ┌───────────────────────────┐
 │           User            │
 ├───────────────────────────┤
 │ string[] tags             │
 │ string email PK,UK "mail" │
 └─────────────┬─────────────┘
               │1
               │uses & serves
               │*
             ┌─┴─┐
             │ B │
             └───┘
```

## Flowchart · Chinese identifiers and safe links · 26 columns

[Mermaid source](../fixtures/flow-han-link.mmd)

```text
 ┌─────────┐      ┌──────┐
 │ 服务-主 ├─────▶│ 客户 │
 └─────────┘      └──────┘
```

## Flowchart · HTML and entities in labels · 26 columns

[Mermaid source](../fixtures/flow-label-markup.mmd)

```text
 ┌────────────┐      ┌───┐
 │ A & B Next ├─────▶│ B │
 └────────────┘      └───┘
1. A & B Next → B: <tag>
```

## Flowchart · Accents, kana, emoji, and links · 33 columns

[Mermaid source](../fixtures/flow-unicode.mmd)

```text
┌─────────┐ naïve ✓  ┌──────────┐
│ é 👩‍💻 🇯🇵 ├─────────▶│ ひらがな │
└─────────┘          └──────────┘
```

## State · Grapheme clusters and nested styles · 16 columns

[Mermaid source](../fixtures/state-unicode-nested.mmd)

```text
      ╭───╮
      │ ● │
      ╰─┬─╯
        │
        ▼
 ┌ Work ───────┐
 │  ╭─────╮    │
 │  │ é👩‍💻 │    │
 │  ╰──┬──╯    │
 │     │       │
 │     ▼résumé │
 │╭────────╮   │
 ││ かな🇯🇵 │   │
 │╰────────╯   │
 └─────────────┘
```

## Flowchart · Edge styles and static steps · 32 columns

[Mermaid source](../fixtures/flow-edge-steps.mmd)

```text
┌────────┐ [1] lookup  ┌───────┐
│ Client ├────────────▶│ Cache │
└────────┘             └───────┘
```

> line 3: animation steps shown as static edge labels

## Sequence · Groups, message direction, and lifetimes · 39 columns

[Mermaid source](../fixtures/sequence-roles.mmd)

```text
┌────────────┐ ┌─────────┐ ┌─────────┐
│ «boundary» │ │ «queue» │ │ «actor» │
│    API     │ │  Jobs   │ │ Worker  │
└──────┬─────┘ └────┬────┘ └─────────┘
       │            │
── box Services: API, Jobs ────────────
       │            │
── end ────────────────────────────────
       │            │
       │  enqueue   │
       ├───────────)│
       │            │
── create Worker ──────────────────────
       │            │           │
       │            │  process  │
       │            ├──────────▶│
       │            │           │
       │            │   done    │
       │            │◄╌╌╌╌╌╌╌╌╌╌┤
       │            │           │
── destroy Worker ─────────────────────
       │            │           │
       │            │   stop    │
       │            ├──────────×│
       │            │
       │ completed  │
       │<╌╌╌╌╌╌╌╌╌╌╌┤
       │            │
┌──────┴─────┐ ┌────┴────┐ ┌─────────┐
│ «boundary» │ │ «queue» │ │ «actor» │
│    API     │ │  Jobs   │ │ Worker  │
└────────────┘ └─────────┘ └─────────┘
```

## ER · Groups and internal directions · 70 columns

[Mermaid source](../fixtures/er-groups.mmd)

```text
┌────────────────────────────────────────────────┐
│                     Stores                     │
│                    ┌──────────────────────────┐│
│┌───────┐*  owns   1│         ACCOUNT          ││1  serves   1┌─────┐
││ ORDER ├───────────┤──────────────────────────┤├─────────────┤ API │
│└───────┘           │ string id PK "Unique ID" ││             └─────┘
│                    └──────────────────────────┘│
└────────────────────────────────────────────────┘
```

These examples cover only a subset of Mermaid syntax. See the [README](../README.md) for reference versions, limits, and verification steps.
