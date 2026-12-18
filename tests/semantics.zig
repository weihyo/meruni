const std = @import("std");
const t = std.testing;
const check = @import("picture.zig");
const Str = []const u8;

fn visible(source: Str, fragments: []const Str) !void {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    errdefer std.debug.print("input: {s}\n", .{source});
    const out = try check.picture(arena.allocator(), source, .{});
    defer out.release();
    const text = try std.mem.join(arena.allocator(), "\n", out.lines);
    for (fragments) |fragment| {
        errdefer std.debug.print("missing {s} in {s}\n", .{ fragment, text });
        try t.expect(std.mem.find(u8, text, fragment) != null);
    }
}

test "class declarations distinguish generic arrays, display labels and nested scopes" {
    try visible("classDiagram; class Box~Map~K,V~~; Box~Map~K,V~~ --> 数据-仓库", &.{ "Box<Map<K,V>>", "数据-仓库" });
    try visible("classDiagram; class Type~T[][]~[\"Holder\"]; Type~T[][]~ --> Other", &.{ "Holder", "▼", "Other" });
    try visible("classDiagram; namespace Outer { namespace Inner { class A }; }; A --> B", &.{ " A ", " B ", "▼" });
    try visible("classDiagram; class A[\"Use {braces}; here\"]{ +name }; A --> B", &.{ "Use {braces}; here", "+name" });
    try visible("classDiagram; Foo--oBar", &.{"oBar"});
    try visible("classDiagram; Foo --o Bar", &.{"◇"});
    try visible("classDiagram; direction LR; A \"left: token\" -- \"right --> token\" B : link: extra", &.{ "left: token", "right --> token", "link: extra" });
    try visible(@embedFile("../fixtures/class-syntax-inline-body.mmd"), &.{ "Repo", "+name: String", "+open(id: int) Result<T>", "Other", "uses" });
}

test "all seven relationships survive class direction changes and exact-fit budgets" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const input = @embedFile("../fixtures/class-complex-topology.mmd");
    const body = input[std.mem.findScalar(u8, input, '\n').? + 1 ..];
    for ([_]Str{ "LR", "RL", "TD", "BT" }) |dir| {
        _ = arena.reset(.free_all);
        const source = try std.fmt.allocPrint(a, "classDiagram\ndirection {s}\n{s}", .{ dir, body });
        const art = try check.picture(a, source, .{});
        defer art.release();
        const text = try std.mem.join(a, "\n", art.lines);
        for ([_]Str{ "owns", "refresh", "writes", "reads", "returns", "clones", "audits" }, 1..) |label, i| {
            try t.expect(std.mem.find(u8, text, label) != null);
            for ("st") |prefix| {
                const endpoint = [_]u8{ prefix, @intCast('0' + i) };
                try t.expectEqual(1, std.mem.count(u8, text, &endpoint));
            }
        }
        const fit = try check.picture(a, source, .{ .columns = art.width });
        defer fit.release();
        try t.expectEqualDeep(art.frame.view(), fit.frame.view());
        try check.reject(.no_fit, source, .{ .columns = art.width - 1 });
    }
}

test "ER aliases on relationship endpoints update the right entity without dropping attributes" {
    try visible("erDiagram\nB }|..o| C : \"detail\"\nA[门店] ||--o{ B : 拥有\nC {\nint id PK, FK\n}", &.{ "门店", "拥有", "1..*", "0..1", "detail", "int id PK, FK" });
    try visible("erDiagram\nA ||--o{ B : owns\nB[\"Account: one\"] ||--|| C : uses", &.{ "Account: one", "owns", "uses" });
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    try check.reject(.invalid_syntax, "erDiagram\nA[First] ||--|| B\nA[Other] ||--|| C", .{});
}

test "flow attributes balance nested values and keep decorated ports" {
    try visible("flowchart LR; A@{shape: DIAmond, meta: {a:b,c:d}, label: \"Check\"}", &.{ "╔═══════╗", "║ Check ║" });
    try visible("flowchart LR; A@{shape: cyl, label: \"DB, 北京}\"}", &.{ "╭", "DB, 北京}" });
    try visible("flowchart LR; A o===x B; A x--x C; B ==> D; C -.-> D", &.{ "o━", "×", "╎", "▶" });
    try visible("flowchart LR; A == approved ==> B", &.{ "approved", "━", "▶" });
    try visible("flowchart LR; A[\"a;b %% c\"] --> B --> C; A -->|\"x;y|z\"| C %% comment", &.{ "a;b %% c", "x;y|z" });
    try visible("flowchart LR; A[A &amp; B] -->|&lt;two&gt;| B[Next]", &.{ "A & B", "<two>" });
    try visible("flowchart LR; left -.-> right; subgraph left[Left group]; A; end; subgraph right[Right group]; B; end", &.{"│    │ A │   ├╌╌╌╌╌▶│    │ B │    │"});
    try visible("flowchart BT\nS[Root] --> X\nsubgraph G\nX[真实目标]\nend", &.{ "Root", "真实目标" });
}

test "state classes end at the first single colon, not at literal colons in descriptions" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const r = try check.picture(arena.allocator(), "stateDiagram; A:::hot: before:::tag; A --> B:::hot: after:::tag; CLASSDEF hot fill:red", .{});
    defer r.release();
    try t.expectEqualStrings("│ before:::tag │", r.lines[1]);
    try t.expectEqualStrings("        ▼after:::tag", r.lines[4]);
    var styled: usize = 0;
    for (r.styled) |m| {
        try t.expectEqualStrings("hot", m.classes[0]);
        const span = m;
        try t.expect(!std.mem.eql(u8, @tagName(span.role), "edgeLabel"));
        if (std.mem.eql(u8, @tagName(span.role), "text")) styled += 1;
    }
    try t.expectEqual(2, styled);
}

test "frontmatter shifts metadata without transferring it between identical labels" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const source = "---\ntitle: Title\n---\nclassDiagram\nclass A[\"Same\"]\nclass B[\"Same\"]\nA --> B\nclass B hot";
    const r = try check.picture(arena.allocator(), source, .{});
    defer r.release();
    try t.expectEqualStrings("title", @tagName(r.rows[0].spans[r.rows[0].spans.len - 1].role));
    try t.expect(r.styled.len > 0);
    for (r.styled) |m| {
        try t.expect(m.row >= 7 and m.row <= 9);
        try t.expectEqualStrings("hot", m.classes[0]);
    }
}

test "nested state scopes keep member ports, parallel labels and descriptions" {
    try visible("stateDiagram-v2; state Outer {; state Inner {; A --> B; }; }; Outside --> A; B --> Outside", &.{ "Outer", "Inner", "│ A │", "│ B │", "╪", "Outside" });
    try visible("stateDiagram; state \"作业\" as A; A: 等待; A: 重试; A --> B", &.{"作业 等待 重试"});
    try visible("stateDiagram-v2; state Outer {; state Inner {; state \"One label\" as A; --; state \"Sibling label\" as A; }; --; Other; }", &.{ "One label", "Sibling label", "Other" });
    try visible("stateDiagram-v2\n[*] --> Running\nRunning --> Done\nnote right of Running : CPU bound", &.{ "Running", "CPU bound", "Done" });
    try visible("stateDiagram-v2\n[*] --> Active\nnote left of Active\n  first line\n  second line\nend note", &.{ "Active", "first line", "second line" });
}

test "flow supports inline style, linkStyle, bidirectional inline text, invisible edges and multiline labels" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const styled = try check.picture(a, "flowchart LR\nA[\"Top\\nBottom\"] <-- \"sync\" --> B\nA ~~~ C\nstyle A fill:#e3f2fd,stroke:#1565c0\nlinkStyle 0 stroke:#ff3", .{});
    defer styled.release();
    const joined = try std.mem.join(a, "\n", styled.lines);
    try t.expect(std.mem.find(u8, joined, "Top") != null);
    try t.expect(std.mem.find(u8, joined, "Bottom") != null);
    try t.expect(std.mem.find(u8, joined, "\\n") == null);
    try t.expect(std.mem.find(u8, joined, "sync") != null);
    try t.expect(std.mem.find(u8, joined, "◄") != null and std.mem.find(u8, joined, "▶") != null);
    try t.expect(std.mem.find(u8, joined, "C") != null);
    try t.expect(styled.frame.definitions().len > 0);
    try t.expect(styled.styled.len > 0);
}

test "edge styles select expanded edges, not a node or an unrelated branch" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const r = try check.picture(a, "flowchart LR; A --> B & C; linkStyle 1 stroke:red", .{});
    defer r.release();
    var tips: usize = 0;
    for (r.styled) |meta| {
        const span = meta;
        try t.expectEqualStrings("edge", @tagName(span.role));
        tips += std.mem.count(u8, span.text, "▶");
    }
    try t.expectEqual(1, tips);
    try check.reject(.unresolved_reference, "flowchart LR; A --> B; linkStyle 1 stroke:red", .{});
    const styles = try check.picture(a, "flowchart LR; A:::style0 --> B; style B fill:blue; classDef style0 fill:red", .{});
    defer styles.release();
    try t.expectEqual(2, styles.frame.definitions().len);
    const frame = try check.picture(a, "flowchart TD; subgraph G; A; end; A --> B; click G \"/a\"", .{});
    defer frame.release();
    var titles: usize = 0;
    for (frame.styled) |meta| {
        try t.expectEqualStrings("/a", meta.href.?);
        const text = meta.text;
        try t.expect(std.mem.find(u8, text, "A") == null);
        titles += std.mem.count(u8, text, "G");
    }
    try t.expectEqual(1, titles);
}

test "legends use source edge numbers, actual markers and distinct endpoint identities" {
    try visible("flowchart LR; A ~~~ B; B ---|this-is-a-long-label-xxxxxxxx| C", &.{"2. B ─ C: this-is-a-long-label-xxxxxxxx"});
    try visible("flowchart LR; subgraph L; A[same]; end; subgraph R; B[same]; end; A <-->|this-is-a-long-label-xxxxxxxx| B", &.{"1. same [A] ↔ same [B]: this-is-a-long-label-xxxxxxxx"});
    try visible("flowchart TD; A o--x|this-is-a-long-label-xxxxxxxx| B; B --> C", &.{"1. A o─× B: this-is-a-long-label-xxxxxxxx"});
}

test "quotes and colors do not change a single edge's fit" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const plain = try check.picture(a, "flowchart LR; A[客户端] -->|请求| B[服务端]", .{ .columns = 26 });
    defer plain.release();
    const styled = try check.picture(a, "flowchart LR; A[\"客户端\"] -->|请求| B[服务端]; style A fill:red", .{ .columns = 26 });
    defer styled.release();
    for (plain.lines, styled.lines) |x, y| try t.expectEqualStrings(x, y);
    try t.expect(styled.styled.len > 0);
}

test "composite notes, generic identity and message direction are visible" {
    try visible("stateDiagram-v2; state Parent {; A --> B; }; note right of Parent : reminder", &.{ "Parent", "reminder", "A", "B" });
    try visible("classDiagram; class Box~T~; Box : int id; Box --> Store", &.{ "Box<T>", "int id", "Store" });
    try visible("sequenceDiagram; box Group; participant A; participant B; end; A->B: hi; A->>B: ok; A-)B: async", &.{ "Group", ">", "▶", ")" });
}

test "expanded diagram limits handle larger sequence, class, pie and cross-scope diagrams" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const seq = try check.picture(a, "sequenceDiagram\nA->>B: 1\nB->>C: 2\nC->>D: 3\nD->>E: 4\nE->>F: 5\nF->>G: 6\nG->>H: 7", .{});
    defer seq.release();
    try t.expect(seq.width > 0);

    const pie = try check.picture(a, "pie\n\"A\":1\n\"B\":2\n\"C\":3\n\"D\":4\n\"E\":5\n\"F\":6\n\"G\":7\n\"H\":8\n\"I\":9\n\"J\":10", .{});
    defer pie.release();
    try t.expectEqual(10, pie.lines.len);

    const cross_2d = try check.picture(a,
        \\flowchart LR
        \\subgraph App["App Host"]
        \\  H[Host] --> C1[Client 1]
        \\  H --> C2[Client 2]
        \\  H --> C3[Client 3]
        \\end
        \\subgraph Local["Local"]
        \\  S1[Server 1] <--> R1(Res A)
        \\  S2[Server 2] <--> R2(Res B)
        \\end
        \\subgraph Net["Net"]
        \\  S3[Server 3] <--> R3(Res C)
        \\end
        \\C1 <--> S1
        \\C2 <--> S2
        \\C3 <--> S3
    , .{});
    defer cross_2d.release();
    // 2D hierarchical ranking keeps multi-subgraph architecture within standard terminal width.
    try t.expect(cross_2d.width <= 90);

    // Cycle-breaking prefers true zero-indegree roots and routes feedback cleanly on an external lane.
    const cycle_with_entry = try check.picture(a,
        \\flowchart LR
        \\Event --> Transition
        \\State --> Transition
        \\Transition --> Commit
        \\Commit --> NewState
        \\Commit --> Outbox
        \\Outbox --> Effects
        \\Effects --> Event
    , .{});
    defer cycle_with_entry.release();
    const joined = try std.mem.join(a, "\n", cycle_with_entry.lines);
    try t.expect(cycle_with_entry.lines.len <= 11);
    try t.expect(std.mem.find(u8, joined, "│ State ├") != null);
    try t.expect(std.mem.find(u8, joined, "│ Event │") != null);

    // The longer return is declared first, but must wrap around the shorter one.
    const nested = try check.picture(a,
        \\flowchart LR
        \\E --> B
        \\A --> B
        \\B --> C
        \\C --> D
        \\D --> E
        \\D -->|反馈| B
    , .{});
    defer nested.release();
    const returns = try std.mem.join(a, "\n", nested.lines);
    try t.expect(std.mem.find(u8, returns, "反馈") != null);
    try t.expect(std.mem.find(u8, returns, "╪") == null);
    try t.expectEqual(1, std.mem.count(u8, returns, "▲"));

    // Pre-merge branch labeling keeps distinct incoming labels unobstructed while
    // merging into one clean centered arrow (in both TD and LR).
    const td_merge = try check.picture(a,
        \\flowchart TD
        \\A[Execution Engine] -->|atomic commit| C[Durable Store]
        \\B[Lease Manager] -->|lease check| C
    , .{});
    defer td_merge.release();
    const td_text = try std.mem.join(a, "\n", td_merge.lines);
    try t.expect(std.mem.find(u8, td_text, "atomic commit") != null);
    try t.expect(std.mem.find(u8, td_text, "lease check") != null);
    try t.expectEqual(1, std.mem.count(u8, td_text, "▼"));

    const lr_merge = try check.picture(a,
        \\flowchart LR
        \\Client -->|HTTP| Gateway
        \\Worker -->|gRPC| Gateway
    , .{});
    defer lr_merge.release();
    const lr_text = try std.mem.join(a, "\n", lr_merge.lines);
    try t.expect(std.mem.find(u8, lr_text, "HTTP") != null);
    try t.expect(std.mem.find(u8, lr_text, "gRPC") != null);
    try t.expectEqual(1, std.mem.count(u8, lr_text, "▶"));
}

test "sequence statements preserve quoted separators, aliases and nested control sections" {
    try visible("sequenceDiagram\nparticipant A as \"AA; 100%%\"; A-->>B: \"payload; %% retained\" %% outside", &.{ "AA; 100%%", "payload; %% retained" });
    try visible("sequenceDiagram\nBrowser->>API: 请求\nactor API as 服务端\nAPI-->>Browser: 返回", &.{ "Browser", "服务端", "请求", "返回", "◄", "▶" });
    try visible("sequenceDiagram\nrect rgb(1,2,3)\nbox Kind\npar One\nA->B: first\nand Two\ncritical R\nB--)A: second\noption S\nbreak Done\nA->A\nend\nend\nend\nend\nend", &.{ "par One", "and Two", "critical R", "option S", "break Done", "first", "second" });
}

test "quoted punctuation stays inside the label through both parsing stages" {
    try visible("flowchart LR; A[\"a \\\" ] ; %% b\"] -->|\"v\\\"|x\"| B", &.{ "a \" ] ; %% b", "v\"|x" });
    try visible("timeline TD; \"10:20\" : \"arrives: ok\"; : \"ready; a %% b\"", &.{ "10:20", "arrives: ok", "ready; a %% b" });
    try visible("flowchart TD; accTitle: path; accDescr: goes down; A --> B", &.{ "path", "goes down", "▼" });
}

test "labels and identity survive formatting, line wrapping and duplicate values" {
    try visible("mindmap\n A\n   b[First]\n      :::style\n       c(C)\n   d{{Last}} %% comment\n B\n   Kid", &.{ "├── First", "│   └── C", "└── Last", "B\n└── Kid" });
    try visible("timeline\nAlpha; Beta : build : ship\n      : publish", &.{ "Alpha", "Beta", "build", "ship", "publish" });
    try visible("gitGraph; commit; branch topic; commit id:\"abcdefghijklmnopqrstuvwxyz中文XYZ\"; switch main; cherry-pick id:\"abcdefghijklmnopqrstuvwxyz中文XYZ\"", &.{ "⟲ abcdefghijklmnopqrstuvwxyz中文XYZ (main)", "abcdefghijklmnopqrstuvwxyz中文XYZ (topic)" });
    try visible("gitGraph; commit id:\"a; b %% c\" tag:\"a &nbsp; b\"", &.{"a; b %% c"});
    try visible("pie title a very long title that would otherwise grow the canvas\n A:1", &.{ "a very long title that would", "otherwise grow the canvas", "100%" });
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const zero = try check.picture(arena.allocator(), "pie; X:0; X:0", .{});
    defer zero.release();
    try t.expectEqual(2, zero.lines.len);
    const narrow = try check.picture(arena.allocator(), "pie\n\"A\": 1\n\"B\": 3", .{ .columns = 13 });
    defer narrow.release();
    try t.expectEqual(13, narrow.width);
    try t.expect(std.mem.endsWith(u8, narrow.lines[0], "25%"));
    try t.expect(std.mem.endsWith(u8, narrow.lines[1], "75%"));
}

test "static step diagnostics retain source location and attach both style selectors" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const result = try check.picture(a, @embedFile("../fixtures/flow-edge-steps.mmd"), .{ .columns = 31 });
    defer result.release();
    try t.expectEqual(1, result.frame.diagnostics().len);
    try t.expect(std.mem.count(u8, @embedFile("../fixtures/flow-edge-steps.mmd")[0..result.frame.diagnostics()[0].range.?.start], "\n") == 2);
    const items = result.styled;
    try t.expectEqual(2, items.len);
    for (items, [_]Str{ "edgeLabel", "edge" }) |meta, role| {
        const span = meta;
        try t.expectEqualStrings(role, @tagName(span.role));
        try t.expectEqual(2, meta.classes.len);
        try t.expectEqualStrings("fast", meta.classes[0]);
        try t.expectEqualStrings("style0", meta.classes[1]);
    }
    const parallel = try check.picture(a, "flowchart LR; A -->|同名| B; A -->|同名| B; linkStyle 0 stroke:red; linkStyle 1 stroke:blue", .{});
    defer parallel.release();
    const spans = parallel.styled;
    try t.expectEqual(4, spans.len);
    for (spans, [_]Str{ "style0", "style0", "style1", "style1" }) |meta, class| {
        try t.expectEqualStrings(class, meta.classes[0]);
        try t.expectEqual(1, meta.classes.len);
    }
}

fn column(lines: []const Str, label: Str) !usize {
    for (lines) |line| if (std.mem.find(u8, line, label)) |i| return @import("../src/width.zig").width(line[0..i]);
    return error.MissingEntity;
}

test "ER endpoints and field comments survive directions, groups and reflow" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src = @embedFile("../fixtures/er-groups.mmd");
    for ([_]?usize{ null, 60 }) |cols| {
        const r = try check.picture(a, src, .{ .columns = cols });
        defer r.release();
        const text = try std.mem.join(a, "\n", r.lines);
        try t.expect(r.width <= (cols orelse 70));
        const account = try column(r.lines, " ACCOUNT ");
        try t.expect(try column(r.lines, " ORDER ") < account);
        try t.expect(try column(r.lines, " API ") > account);
        for ([_]Str{ "owns", "serves", "Unique", "ID", "Stores", "API" }) |word| try t.expectEqual(1, std.mem.count(u8, text, word));
    }
    try visible("erDiagram; CAR 1 to zero or more DRIVER : owns; DRIVER many(0) optionally to 0+ JOB : does", &.{ "CAR", "DRIVER", "JOB", "owns", "does", "╎", "*" });
}

test "participants have one identity, distinct messages, and independently checked URLs" {
    try visible(@embedFile("../fixtures/sequence-roles.mmd"), &.{ "box Services: API, Jobs", "«boundary»", "«queue»", "create Worker", "destroy Worker", "×", "◄", "▶", "─)", "<╌" });
    try visible("sequenceDiagram; A<<-->>B: #9829; #infin;; A()->>B: send; A->>()B: receive", &.{ "♥ ∞", "◄", "▶", "○" });
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const r = try check.picture(a,
        \\sequenceDiagram
        \\participant A@{"type":"database","alias":"old"} as User DB
        \\links A: {"docs":"/db","home":"https://example.test"}
        \\A->>B: ping
    , .{});
    defer r.release();
    const text = try std.mem.join(a, "\n", r.lines);
    try t.expectEqual(2, std.mem.count(u8, text, "User DB"));
    try t.expectEqual(0, std.mem.count(u8, text, "old"));
    var names: usize = 0;
    for (r.styled) |meta| {
        const span = meta;
        if (!std.mem.eql(u8, @tagName(span.role), "text")) continue;
        const docs = std.mem.eql(u8, span.text, "docs");
        try t.expect(docs or std.mem.eql(u8, span.text, "home"));
        try t.expectEqualStrings(if (docs) "/db" else "https://example.test", meta.href.?);
        names += 1;
    }
    try t.expectEqual(2, names);
}

test "generic uses resolve to one class even before the declaration" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const result = try check.picture(arena.allocator(), "classDiagram; Box --> Store; namespace Cache {; class Box~T~; }; Box : int id; note for Box \"typed\"; Box~T~ <|--|> Other", .{});
    defer result.release();
    const text = try std.mem.join(arena.allocator(), "\n", result.lines);
    try t.expectEqual(1, std.mem.count(u8, text, "Box"));
    for ([_]Str{ "Box<T>", "Cache", "typed", "int id" }) |fragment| try t.expect(std.mem.find(u8, text, fragment) != null);
    try t.expectEqual(2, std.mem.count(u8, text, "◁"));
}

test "narrow layouts keep the original axis, words, and all parallel regions" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const flow = try check.picture(a, "flowchart LR; A[Red fox] --> B[Blue bird]", .{ .columns = 22 });
    defer flow.release();
    try t.expect(flow.width <= 22);
    const text = try std.mem.join(a, "\n", flow.lines);
    for ([_]Str{ "Red", "fox", "Blue", "bird", "▶" }) |token| try t.expectEqual(1, std.mem.count(u8, text, token));
    const state = try check.picture(a, "stateDiagram-v2; state P {; Alpha; --; Beta; }", .{ .columns = 20 });
    defer state.release();
    try t.expect(state.width <= 20);
    const body = try std.mem.join(a, "\n", state.lines);
    try t.expect(std.mem.find(u8, body, "Alpha").? < std.mem.find(u8, body, "Beta").?);
    try visible("flowchart LR\nA[\"`first; **one**\nsecond %% literal`\"] --> B", &.{ "first; one", "second %% literal" });
}

test "search budget exhaustion is not a syntax error and does not affect later renders" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]Str{ "flowchart LR; A --> B", "flowchart TD; subgraph G; A; end; A --> B" }) |src| {
        try check.reject(.limit_exceeded, src, .{ .limits = .{ .max_search_steps = 0 } });
        const art = try check.picture(a, src, .{});
        defer art.release();
        try t.expect(art.lines.len > 0);
        for (art.rows) |line| {
            for (line.spans) |sp| {
                if (sp.role == .edge) break;
            } else continue;
            break;
        } else return error.MissingEdge;
    }
}

test "cross-scope top links move colliding CJK subgraph titles inside without breaking width" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const width_mod = @import("../src/width.zig");
    const src =
        \\flowchart TD
        \\A --- Sub1
        \\subgraph Sub1[中文子图标题测试]
        \\  X --> Y
        \\end
        \\Y --> B
        \\click Sub1 "/sub"
    ;
    const r = try check.picture(a, src, .{});
    defer r.release();
    for (r.lines) |line| try t.expect(width_mod.width(line) <= r.width);
    const text = try std.mem.join(a, "\n", r.lines);
    try t.expect(std.mem.find(u8, text, "│ 中文子图标题测试 │") != null);
    var title_linked = false;
    for (r.styled) |meta| {
        if (std.mem.find(u8, meta.text, "中文子图标题测试") != null) {
            try t.expectEqualStrings("/sub", meta.href.?);
            title_linked = true;
        }
    }
    try t.expect(title_linked);
}

test "wide Note over centers on target without overwriting adjacent sequence lifelines" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\sequenceDiagram
        \\A->>B: 1
        \\B->>C: 2
        \\Note over A: this note is so long that it would swallow participant B and C
    ;
    const r = try check.picture(a, src, .{});
    defer r.release();
    const note_row = for (r.lines, 0..) |line, idx| {
        if (std.mem.find(u8, line, "this note is so long") != null) break idx;
    } else return error.MissingNote;
    const b_col = try column(r.lines, "│ B │") + 2;
    const c_col = try column(r.lines, "│ C │") + 2;
    // The lifelines of B and C must stay intact to the right of A's note box:
    // 2 borders for the note box + 2 intact vertical lifelines = 4 '│' glyphs.
    try t.expectEqual(@as(usize, 4), std.mem.count(u8, r.lines[note_row], "│"));
    try t.expect(b_col < c_col);
    const width_mod = @import("../src/width.zig");
    try t.expect(width_mod.width(r.lines[note_row]) >= c_col);
}

test "mindmap preserves parenthesized text and double-circle shapes; titles and entities decode consistently" {
    try visible("mindmap\n  Root\n    Hello (world)\n    Hello [2025]\n    a(((Double)))", &.{ "├── Hello (world)", "├── Hello [2025]", "└── Double" });
    try visible("pie title A &amp; B\n\"C &amp; D\": 1", &.{ "A & B", "C & D" });
    try visible("timeline\ntitle A &amp; B\n2025 : C &amp; D", &.{ "── A & B ──", "2025 ─ C & D" });
    try visible("stateDiagram-v2\nstate \"A &amp; B\" as A\nA --> B: X &lt; Y", &.{ "A & B", "X < Y" });
    try visible("classDiagram\nA \"1 &amp; 2\" --> B", &.{"1 & 2"});
    try visible("erDiagram\n\"R&amp;D\" ||--o{ Deal : owns\nUser {\n  string\tid PK\n}", &.{ "R&D", "string id PK" });
    try visible("gitGraph\ncommit id: \"a\" TYPE: HIGHLIGHT", &.{"◉ a (main)"});
}

test "classDiagram multi-target class directive, flow multi-key annotations, bus fallback, LR return merge, and narrow timeline" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const cls = try check.picture(a, "classDiagram\nA --> B\nclassDef hot fill:red\nclass A,B hot", .{});
    defer cls.release();
    var styled_nodes: usize = 0;
    for (cls.styled) |meta| {
        const span = meta;
        if (std.mem.eql(u8, @tagName(span.role), "text")) styled_nodes += 1;
        try t.expectEqualStrings("hot", meta.classes[0]);
    }
    try t.expectEqual(@as(usize, 2), styled_nodes);

    const ann = try check.picture(a, "flowchart LR\nA e1@--> B\ne1@{ step: 1, animate: true, curve: linear }", .{});
    defer ann.release();
    try t.expectEqual(@as(usize, 2), ann.frame.diagnostics().len);
    const ann_text = try std.mem.join(a, "\n", ann.lines);
    try t.expect(std.mem.find(u8, ann_text, "[1]") != null);

    // Bus layout exceeding columns must fall back to attempt() when attempt() fits.
    const fb = try check.picture(a, "flowchart TD\nA --> B & C & D\nB --> E\nC --> E\nD --> E\nE -->|back_edge_label| A", .{ .columns = 25 });
    defer fb.release();
    try t.expect(fb.width <= 25);

    // LR external return lanes share a merged vertical entry rail (├) when targeting the same node.
    const lr_ret = try check.picture(a, "flowchart LR\nA --> B --> C --> D\nC --> A\nD --> A", .{});
    defer lr_ret.release();
    const lr_text = try std.mem.join(a, "\n", lr_ret.lines);
    try t.expect(std.mem.find(u8, lr_text, "├") != null);
    try t.expect(lr_ret.width <= 35);

    // Timeline wraps multi-word events to fit narrow columns without splitting short words.
    const tl = try check.picture(a, "timeline\n2025 : a moderately long event description here", .{ .columns = 25 });
    defer tl.release();
    try t.expect(tl.width <= 25);
    const tl_text = try std.mem.join(a, "\n", tl.lines);
    for ([_]Str{ "moderately", "description", "here" }) |word| try t.expect(std.mem.find(u8, tl_text, word) != null);
    try check.reject(.no_fit, "timeline\n2025 : description", .{ .columns = 15 });

    // Per-diagram limits apply before layout.
    try check.reject(.limit_exceeded, "timeline\n2025 : a\n2026 : b", .{ .limits = .{ .max_timeline_rows = 1 } });
    try check.reject(.limit_exceeded, "mindmap\n  A\n    B", .{ .limits = .{ .max_mindmap_depth = 1 } });
    try check.reject(.limit_exceeded, "gitGraph\ncommit\nbranch b\ncommit", .{ .limits = .{ .max_git_branches = 1 } });
    try check.reject(.limit_exceeded, "erDiagram\nU {\n  int a\n  int b\n}", .{ .limits = .{ .max_box_members = 1 } });
    try check.reject(.limit_exceeded, "sequenceDiagram\nA->>+B: hi\nB-->>-A: ok", .{ .limits = .{ .max_activations = 0 } });
}

test "cross-scope mixed line styles and bidirectional edges do not falsely merge into junctions" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const mixed = try check.picture(a, @embedFile("../fixtures/eval/flow-microservices-gateway.mmd"), .{});
    defer mixed.release();
    try t.expect(mixed.width <= 80);
    const mixed_text = try std.mem.join(a, "\n", mixed.lines);
    // Solid Order->Postgres and dotted Order-.->Metrics cross straight through (╪), never joining as ┼.
    try t.expect(std.mem.find(u8, mixed_text, "╌┼╌") == null);
    try t.expect(std.mem.find(u8, mixed_text, "╌╪╌") != null);

    // Bidirectional and unidirectional edges targeting the same node in a scoped graph stay distinct.
    const bidir = try check.picture(a,
        \\flowchart LR
        \\subgraph L
        \\  A
        \\  B
        \\end
        \\subgraph R
        \\  C
        \\end
        \\A --> C
        \\B <--> C
    , .{});
    defer bidir.release();
    const bidir_text = try std.mem.join(a, "\n", bidir.lines);
    try t.expectEqual(@as(usize, 2), std.mem.count(u8, bidir_text, "▶"));
    try t.expectEqual(@as(usize, 1), std.mem.count(u8, bidir_text, "◄"));
}

test "explicit view: collapsed summarizes subgraphs, aggregates boundary links, preserves frame metadata, and emits diagnostics" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\flowchart LR
        \\subgraph Edge["Edge Gateway"]
        \\  WAF[WAF Filter] --> Router[API Router]
        \\  Router <--> Auth[OAuth2 Auth]
        \\end
        \\subgraph Core["Core Services"]
        \\  Order[Order Svc] --> Billing[Billing Svc]
        \\end
        \\Router --> Order
        \\Auth --> Order
        \\Edge@{ view: collapsed }
        \\click Edge "/edge"
        \\style WAF fill:red
    ;
    const r = try check.picture(a, src, .{});
    defer r.release();
    try t.expectEqual(@as(usize, 1), r.frame.diagnostics().len);
    try t.expect(std.mem.find(u8, r.frame.diagnostics()[0].message, "subgraph Edge collapsed (3 nodes hidden, 1 link aggregated)") != null);
    const text = try std.mem.join(a, "\n", r.lines);
    try t.expect(std.mem.find(u8, text, "Edge Gateway") != null);
    try t.expect(std.mem.find(u8, text, "[3 nodes]") != null);
    try t.expect(std.mem.find(u8, text, "WAF Filter") == null);
    try t.expect(std.mem.find(u8, text, "Order Svc") != null);
    try t.expect(std.mem.find(u8, text, "Billing Svc") != null);
    var linked = false;
    for (r.styled) |meta| {
        if (meta.href) |href| if (std.mem.eql(u8, href, "/edge")) {
            linked = true;
        };
    }
    try t.expect(linked);

    // Later expanded overrides earlier collapsed, restoring full detail with zero warnings.
    const expanded = try check.picture(a, src ++ "\nEdge@{ view: expanded }\n", .{});
    defer expanded.release();
    try t.expectEqual(@as(usize, 0), expanded.frame.diagnostics().len);
    const exp_text = try std.mem.join(a, "\n", expanded.lines);
    try t.expect(std.mem.find(u8, exp_text, "WAF Filter") != null);
}

test "gantt, xychart-beta, multi-line accDescr, sequence autonumber step/off, and gitGraph BT" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const gantt_src = @embedFile("../fixtures/eval/gantt-release-schedule.mmd");
    const gantt = try check.picture(a, gantt_src, .{ .columns = 56 });
    defer gantt.release();
    try t.expect(gantt.width <= 56);
    const gantt_text = try std.mem.join(a, "\n", gantt.lines);
    for ([_]Str{ "Q2 Platform Release & Migration", "Planning", "Core Router Engine", "GA Freeze", "◆", "2026-04-01" }) |tok| {
        try t.expect(std.mem.find(u8, gantt_text, tok) != null);
    }
    try check.reject(.limit_exceeded, gantt_src, .{ .limits = .{ .max_gantt_tasks = 2 } });

    const xy_src = @embedFile("../fixtures/eval/xychart-throughput-latency.mmd");
    const xy = try check.picture(a, xy_src, .{ .columns = 42 });
    defer xy.release();
    try t.expect(xy.width <= 42);
    const xy_text = try std.mem.join(a, "\n", xy.lines);
    for ([_]Str{ "Monthly Throughput & P99 Trend", "Requests (k/s)", "Jan", "Aug", "●", "█" }) |tok| {
        try t.expect(std.mem.find(u8, xy_text, tok) != null);
    }
    const grouped_xy = try check.picture(a, "xychart-beta\nx-axis [Q1, Q2, Q3]\nbar [30, 60, 90]\nbar [50, 40, 80]", .{});
    defer grouped_xy.release();
    const grouped_text = try std.mem.join(a, "\n", grouped_xy.lines);
    try t.expect(std.mem.find(u8, grouped_text, "█") != null and std.mem.find(u8, grouped_text, "▓") != null);
    try check.reject(.limit_exceeded, xy_src, .{ .limits = .{ .max_xy_points = 4 } });
    const huge = try check.picture(a, "xychart; x-axis 0 --> 1e308; line [1,2,3,4]", .{});
    defer huge.release();
    try t.expect(std.mem.find(u8, huge.lines[huge.lines.len - 1], "inf") == null);

    try visible("flowchart LR\naccDescr {\n  line one\n  line two\n}\nA --> B", &.{"line one line two"});
    try visible("sequenceDiagram\nautonumber 10 5\nA->>B: first\nB-->>A: second\nautonumber off\nA->>B: bare", &.{ "10. first", "15. second", "bare" });

    const bt = try check.picture(a, "gitGraph BT\ncommit id: \"init\"\nbranch feat\ncommit id: \"work\"\ncheckout main\nmerge feat id: \"done\"", .{});
    defer bt.release();
    const bt_text = try std.mem.join(a, "\n", bt.lines);
    try t.expect(std.mem.find(u8, bt_text, "init").? < std.mem.find(u8, bt_text, "done").?);
}

test "collapsed labels keep substrings, bidirectional fanout stays budgeted, and unlabeled vertical bus avoids phantom cell padding" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const collapsed = try check.picture(a,
        \\flowchart LR
        \\  C
        \\  subgraph S [Svc]
        \\    A
        \\    B
        \\    D
        \\  end
        \\  A -->|read_write| C
        \\  B -->|read| C
        \\  D -->|read| C
        \\  S@{ view: collapsed }
    , .{});
    defer collapsed.release();
    const collapsed_text = try std.mem.join(a, "\n", collapsed.lines);
    try t.expect(std.mem.find(u8, collapsed_text, "read_write / read") != null);
    try t.expect(std.mem.find(u8, collapsed_text, "read / read") == null);

    const bidir_src =
        \\flowchart LR
        \\  subgraph S1
        \\    A <--> B
        \\    A <--> C
        \\  end
        \\  subgraph S2
        \\    D --> E
        \\    D --> F
        \\  end
        \\  B --> D
    ;
    const bidir = try check.picture(a, bidir_src, .{ .limits = .{ .max_candidates = 3 } });
    defer bidir.release();
    const bidir_text = try std.mem.join(a, "\n", bidir.lines);
    try t.expect(std.mem.find(u8, bidir_text, "│ D ├─┤") != null);

    const bus_src = "flowchart TD\nA --> B\nA --> C";
    const natural = try check.picture(a, bus_src, .{});
    defer natural.release();
    const tight = try check.picture(a, bus_src, .{ .limits = .{ .max_cells = 250 } });
    defer tight.release();
    try t.expectEqual(natural.width, tight.width);
    try t.expectEqual(natural.lines.len, tight.lines.len);
    try check.reject(.no_fit, bus_src, .{ .columns = 3, .limits = .{ .max_cells = 250 } });
}
