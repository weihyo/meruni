//! A valid prefix must never cause an invalid diagram to render partially.
const check = @import("picture.zig");

fn reject(expected: check.Reason, source: []const u8, columns: ?usize) !void {
    try check.reject(expected, source, .{ .columns = columns });
}

test "reject invalid input: frontmatter" {
    try reject(.invalid_syntax, "---\ntitle: unfinished\nmindmap\n Root", null);
}

test "reject invalid input: classDiagram" {
    try reject(.invalid_syntax, "classDiagram; class A { +open( }", null);
    try reject(.invalid_syntax, "classDiagram; class A[", null);
    try reject(.invalid_syntax, "classDiagram; class A[]", null);
    try reject(.invalid_syntax, "classDiagram; class A{+name", null);
    try reject(.invalid_syntax, "classDiagram; class A~B", null);
    try reject(.invalid_syntax, "classDiagram\nA --> B \"2\"", null);
    try reject(.invalid_syntax, "classDiagram\nA --> \"2\"", null);
    try reject(.invalid_syntax, "classDiagram\nA <|-- B\nA <|-- ?", null);
    try reject(.invalid_syntax, "classDiagram\nA <|-- B\nB -->", null);
    try reject(.invalid_syntax, "classDiagram\nA \"1 --> B", null);
    try reject(.invalid_syntax, "classDiagram\nA \"first\" \"second\" --> B", null);
    try reject(.invalid_syntax, "classDiagram\nclass A {\n+call(\n}", null);
    try reject(.invalid_syntax, "classDiagram\nclass A {\n+x", null);
    try reject(.invalid_syntax, "classDiagram\nclass A[\"missing\"", null);
    try reject(.invalid_syntax, "classDiagram\nclass A\n}", null);
    try reject(.invalid_syntax, "classDiagram\nnamespace Models {\nclass A", null);
    try reject(.invalid_syntax, "classDiagram\nnamespace {\nclass A\n}", null);
    try reject(.invalid_syntax, "classDiagram\nclass A\nnote \" \"", null);
    try reject(.invalid_syntax, "classDiagram\nclass A\nnote for A \" \"", null);
}

test "reject invalid input: erDiagram" {
    try reject(.invalid_syntax, "erDiagram\nA &&--o{ B", null);
    try reject(.invalid_syntax, "erDiagram\nA {\nint id PK", null);
    try reject(.invalid_syntax, "erDiagram\nA {\nint\n}", null);
}

test "reject invalid input: flowchart" {
    try reject(.invalid_syntax, "flowchart LR; & A --> B", null);
    try reject(.invalid_syntax, "flowchart LR; A &", null);
    try reject(.invalid_syntax, "flowchart LR; A && B --> C", null);
    try reject(.invalid_syntax, "flowchart LR; A --> B &", null);
    try reject(.invalid_syntax, "flowchart LR; A --> B; click A call f \"https://example.test\"", null);
    try reject(.unsafe_link, "flowchart LR; A --> B; click A href \"javascript:alert(1)\" \"hint\" _blank", null);
    try reject(.invalid_syntax, "flowchart LR; A =-=> B", null);
    try reject(.invalid_syntax, "flowchart LR; A o===x", null);
    try reject(.invalid_syntax, "flowchart LR; A@{shape: ,label: Bad}", null);
    try reject(.invalid_syntax, "flowchart LR; A@{shape: cyl", null);
    try reject(.invalid_syntax, "flowchart LR; A@{shape: cyl, label:\"Bad}", null);
    try reject(.invalid_syntax, "flowchart LR; A[X] --> B; A[Y] --> C", null);
    try reject(.invalid_syntax, "flowchart LR; A[open --> B", null);
    try reject(.invalid_syntax, "flowchart LR; A[客户端] -->|请求| B[服务端]; click B", null);
    try reject(.invalid_syntax, "flowchart LR\n  A[客户端] -->|请求| B[服务端]\n  A -->|命中| C[缓存]\nA --> B[重复]", 80);
    try reject(.invalid_syntax, "flowchart LR\n  A[客户端] -->|请求| B[服务端]\n  A -->|命中| C[缓存]\nB -bad-> A", 80);
    try reject(.invalid_syntax, "flowchart LR\n A --> B\n classDef __proto__ fill:red", null);
    try reject(.invalid_syntax, "flowchart LR\n A --> B\n style A __proto__:red", null);
    try reject(.invalid_syntax, "flowchart LR\n A --> B\n linkStyle bad stroke:red", null);
    try reject(.invalid_syntax, "flowchart LR\n A --> B\n linkStyle 0 constructor:red", null);
    try reject(.unsafe_link, "flowchart LR\n A --> B\n click A \"//example.test/a\"", null);
    try reject(.unsafe_link, "flowchart LR\n A --> B\n click A \"https://\"", null);
    try reject(.unsafe_link, "flowchart LR\n A --> B\n click A \"https://a b\"", null);
    try reject(.unsafe_link, "flowchart LR\n A --> B\n click A \"javascript:alert(1)\"", null);
    try reject(.invalid_syntax, "flowchart TD\nsubgraph G\n A", 80);
    try reject(.invalid_syntax, "flowchart TD\nsubgraph G\n A\nend\nend", 80);
    try reject(.invalid_syntax, "flowchart; A -->", null);
}

test "reject invalid input: gitGraph" {
    try reject(.invalid_syntax, "gitGraph; commit id:\"open", null);
    try reject(.invalid_syntax, "gitGraph\nbranch first", null);
    try reject(.invalid_syntax, "gitGraph\ncommit tag: \"unterminated", null);
    try reject(.invalid_syntax, "gitGraph\ncommit type: ILLEGAL", null);
    try reject(.invalid_syntax, "gitGraph\ncommit\nbranch b order: not-a-number", null);
    try reject(.unresolved_reference, "gitGraph\ncommit\ncheckout unknown", null);
    try reject(.unresolved_reference, "gitGraph\ncommit\ncherry-pick id: \"missing\"", null);
    try reject(.unresolved_reference, "gitGraph\ncommit\ncherry-pick id:\"missing\"", null);
    try reject(.invalid_syntax, "gitGraph\ncommit\nmerge main", null);
}

test "reject invalid input: pie" {
    try reject(.invalid_syntax, "pie showData\n  title 请求分布\n  \"命中\" : -65\n  \"回源\" : 25\n  \"错误\" : 10\n", 80);
    try reject(.invalid_syntax, "pie showData\n  title 请求分布\n  \"命中\" : NaN\n  \"回源\" : 25\n  \"错误\" : 10\n", 80);
    try reject(.invalid_syntax, "pie showData\n  title 请求分布\n  \"命中\" : inf\n  \"回源\" : 25\n  \"错误\" : 10\n", 80);
    try reject(.invalid_syntax, "pie; A:", null);
}

test "reject invalid input: resource, layout and character boundaries" {
    try reject(.unresolved_reference, "flowchart LR\n A --> B\n click C \"/docs\"", null);
    try reject(.unresolved_reference, "flowchart LR\n A --> B\n style C fill:red", null);
    try reject(.layout_unsupported, "flowchart TD; A; B; C; D; E;A --> B;A --> D;A --> E;B --> C;B --> D;B --> E;C --> D;D --> E;", null);
    try reject(.layout_unsupported, "flowchart TD; A; B; C; D; E;A --> B;A --> D;A --> E;B --> C;B --> D;C --> D;C --> E;D --> E;", null);
    try reject(.layout_unsupported, "flowchart TD; A; B; C; D; E;A --> B;A --> E;B --> D;B --> E;C --> D;D --> E;", null);
    try reject(.layout_unsupported, "flowchart TD\n A[One]\nsubgraph G\n A[Other] --> B\nend\nB --> C", 80);
    try reject(.layout_unsupported, "stateDiagram-v2; state Parent {; A --> X; --; B --> X; }; Outside --> X", null);
    try reject(.limit_exceeded, "flowchart LR; A1&A2&A3&A4&A5&A6&A7&A8&A9&A10&A11&A12&A13&A14 --> B1&B2&B3&B4&B5&B6&B7&B8&B9&B10&B11&B12&B13&B14", null);
    try reject(.unsafe_text, "classDiagram\nA \"\u{202e}\" --> B", null);
    try reject(.unsafe_text, "flowchart LR; A[bad\x1b] -->|请求| B[服务端]", null);
    try reject(.unsafe_text, "flowchart LR\nA[\"x\u{202e}y\"] --> B", null);
    try reject(.unsafe_text, "flowchart LR\nA[\"x\u{2067}y\"] --> B", null);
    try reject(.unsafe_text, "flowchart LR\nA[\"x\x1by\"] --> B", null);
    try reject(.unsafe_text, "timeline\nToday : \u{202e}", null);
}

test "reject invalid input: sequenceDiagram" {
    try reject(.invalid_syntax, "sequenceDiagram\n  participant C as 客户端\n  participant S as 服务端\n  C->>S: 发起请求\n  S-->>?: 返回结果\n", 80);
    try reject(.invalid_syntax, "sequenceDiagram\n A->>!: 请求", null);
    try reject(.invalid_syntax, "sequenceDiagram\n participant A as AA\n A->>B: hi\n participant A as AB", null);
    try reject(.invalid_syntax, "sequenceDiagram\nA-->>-B: no active sender", 120);
    try reject(.invalid_syntax, "sequenceDiagram\nA->>B: valid; else without alt", 120);
    try reject(.invalid_syntax, "sequenceDiagram\nA->>B: valid\nNote left of A,B: ambiguous", 120);
    try reject(.invalid_syntax, "sequenceDiagram\nA->>B: valid\nactivate ???", 120);
    try reject(.invalid_syntax, "sequenceDiagram\nA->>B: valid\nend", 120);
    try reject(.invalid_syntax, "sequenceDiagram\nA->>B: valid\nfuture unknown syntax", 120);
    try reject(.invalid_syntax, "sequenceDiagram\nalt OK\nA->>B: valid\nand wrong\nend", 120);
    try reject(.invalid_syntax, "sequenceDiagram\nloop repeat\nA->>B: valid", 120);
}

test "reject invalid input: stateDiagram" {
    try reject(.invalid_syntax, "stateDiagram-v2\nA\n}", null);
    try reject(.invalid_syntax, "stateDiagram-v2\nstate A {\n --\n }", null);
    try reject(.invalid_syntax, "stateDiagram-v2\nstate A {\n B\n --\n C", null);
    try reject(.invalid_syntax, "stateDiagram-v2\nstate A {\n B\n --\n C\n }\n }", null);
    try reject(.invalid_syntax, "stateDiagram-v2\nstate Foo {\nA", null);
    try reject(.invalid_syntax, "stateDiagram-v2\nstate Foo {\n}", null);
    try reject(.invalid_syntax, "stateDiagram-v2\nstate \"missing\"", null);
    try reject(.invalid_syntax, "stateDiagram-v2\nA --> B\nnote right of A\n  unterminated", null);
    try reject(.invalid_syntax, "stateDiagram-v2\nA --> B\nnote over A : invalid side", null);
}

test "reject invalid input: timeline" {
    try reject(.invalid_syntax, "timeline\n: orphan", null);
    try reject(.invalid_syntax, "timeline\nOne : ", null);
    try reject(.invalid_syntax, "timeline\nOne : ok\nsection New\n: orphan", null);
    try reject(.invalid_syntax, "timeline\nOne : ok\nsection", null);
}

test "reject invalid input: identities, edge attributes and decoded participant data" {
    for ([_][]const u8{
        "flowchart LR; A step@--> B; C step@--> D",

        "flowchart LR; A --> B; click A callback \"hint\"",

        "sequenceDiagram; participant A@{\"type\":\"unknown\"}",
        "sequenceDiagram; create participant B; A->>C: hi",
        "sequenceDiagram; A->>B: hi; destroy B; B->>A: bye; A->>B: after",
        "sequenceDiagram; A->>B: hi; destroy B; B->>A: bye; activate B",
        "flowchart TD; subgraph S; A; end; subgraph Empty; end; A --> B",
        "flowchart LR; A@{ label: \"\" } --> B",
        "gitGraph; branch feat; checkout main; commit; merge feat",
        "gitGraph bogus\ncommit",
        "mindmap\n  Root\n    \u{200b}\n      :::hot",
        "flowchart LR\naccDescr {\n  unclosed\nA --> B",
        "sequenceDiagram\nautonumber 10 0\nA->>B: hi",
        "gantt\nTask : 2026-02-30, 5d",

        "gantt\nTask : 2026-04-10, 2026-04-05",
        "xychart-beta\nx-axis [a, b]\nbar [1, 2, 3]",
        "xychart-beta\ny-axis 100 --> 10\nbar [20, 30]",
        "xychart-beta\nbar [1, NaN]",
        "classDiagram; class Box~T~; Box~U~ --> Store",
        "erDiagram; subgraph Group; A",
        "flowchart LR\nA -->|\u{200b}| B",
        "flowchart LR\n\u{200b} --> B",
        "stateDiagram-v2\n\u{200b} --> B",
        "sequenceDiagram\nA->>B: \u{200b}",
        "sequenceDiagram\nNote over A:  ",
        "pie title \u{200b}\n\"A\" : 1",
    }) |s| try reject(.invalid_syntax, s, null);
    try reject(.unresolved_reference, "flowchart LR; A --> B; unknown@{step:1}", null);
    try reject(.unresolved_reference, "flowchart LR; A --> B; linkStyle 0,1 stroke:red", null);
    try reject(.unsafe_link, "sequenceDiagram; links A: {\"bad\":\"javascript:alert(1)\"}", null);
    try reject(.unsafe_link, "sequenceDiagram; links A: {\"bad\":\"//site\"}", null);
    try reject(.unresolved_reference, "gantt\nTask : after missing, 5d", null);
    for ([_][]const u8{
        "sequenceDiagram; participant A@{\"alias\":\"a\\u202eb\"}",
        "sequenceDiagram; links A: {\"a\\u001bb\":\"/ref\"}",
        "---\ntitle: \"a\tb\"\n---\nflowchart LR\nA --> B",
        "---\ntitle: \"a\rb\"\n---\nflowchart LR\nA --> B",
        "flowchart LR\naccTitle: a\tb\nA --> B",
        "flowchart LR\nA[a\rb] --> B",
        "pie title a\tb\n\"A\": 1",
        "timeline\ntitle a\tb\n2025 : ship",
        "stateDiagram-v2\nstate \"a\tb\" as A\nA --> B",
        "stateDiagram-v2\nA --> B: a\rb",
        "classDiagram\nA \"1\t2\" --> B",
        "classDiagram\nclass A {\n<<a\tb>>\n}",
        "classDiagram\nclass `a\tb`\n`a\tb` --> C",
        "erDiagram\n\"a\tb\" ||--o{ C : owns",
        "gitGraph\ncommit\nbranch \"a\tb\"\ncommit",
    }) |s| try reject(.unsafe_text, s, null);
}
