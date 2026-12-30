const std = @import("std");
const t = std.testing;
const core = @import("../src/meruni.zig");
const width = @import("../src/width.zig").width;

const run = core.Run{ .allocator = t.allocator };

fn expectOk(result: anytype) !@TypeOf(result.ok) {
    return switch (result) {
        .ok => |v| v,
        .err => |err| {
            if (err.reason == .out_of_memory) return error.OutOfMemory;
            std.debug.print("unexpected diagnostic: {any}\n", .{err});
            return error.UnexpectedDiagnostic;
        },
    };
}

fn compareFrames(a: *core.Frame, b: *core.Frame) !void {
    try t.expectEqual(a.size(), b.size());
    try t.expectEqualDeep(a.lines(), b.lines());
    try t.expectEqualDeep(a.styles(), b.styles());
    try t.expectEqualDeep(a.definitions(), b.definitions());
    try t.expectEqualDeep(a.diagnostics(), b.diagnostics());
    for (a.lines()) |line| {
        try t.expect(width(line.text) <= a.size().width);
        var end: usize = 0;
        for (line.spans) |span| {
            try t.expectEqual(end, span.start);
            try t.expect(std.unicode.utf8ValidateSlice(line.text[span.start..span.end]));
            if (span.style) |index| try t.expect(index < a.styles().len);
            end = span.end;
        }
        try t.expectEqual(end, line.text.len);
    }
}

test "reflow after failures leaves all diagram families unchanged" {
    inline for (.{
        "flow-subgraph-mixed-nested", "flow-edge-steps", "state-parallel",              "sequence-activation",
        "eval/class-compiler-ir",     "er-groups",       "mindmap",                     "timeline",
        "gitgraph",                   "pie",             "eval/gantt-release-schedule", "eval/xychart-throughput-latency",
    }) |name| {
        const input = @embedFile("../fixtures/" ++ name ++ ".mmd");
        const doc = try expectOk(core.parse(run, input));
        defer doc.release();
        const wide = try expectOk(doc.render(run, .{ .columns = 120 }));
        defer wide.release();
        var limited = run;
        limited.limits.max_candidates = 0;
        const Step = struct { view: core.Viewport = .{}, execution: core.Run = run };
        for ([_]Step{
            .{ .view = .{ .columns = 120 } },
            .{ .view = .{ .columns = 40 } },
            .{ .view = .{ .rows = 1 } },
            .{ .execution = limited },
            .{ .view = .{ .columns = 80 } },
            .{ .view = .{ .columns = 120 } },
        }) |step| {
            const result = doc.render(step.execution, step.view);
            const independent = core.render(step.execution, input, step.view);
            switch (result) {
                .err => |err| {
                    try t.expectEqualDeep(err, independent.err);
                    try t.expect(step.view.columns != 120);
                    if (step.view.rows == 1) try t.expectEqual(@as(?usize, 1), err.reason.no_fit.rows);
                    if (step.execution.limits.max_candidates == 0) try t.expectEqual(.candidates, err.reason.limit_exceeded.resource);
                },
                .ok => |frame| {
                    defer frame.release();
                    const other = try expectOk(independent);
                    defer other.release();
                    try compareFrames(frame, other);
                    try t.expect(step.execution.limits.max_candidates != 0);
                    if (step.view.rows) |rows| try t.expect(frame.size().height <= rows);
                    if (step.view.columns == 120) try compareFrames(wide, frame);
                },
            }
        }
    }
}

test "layout keeps source, frame keeps text and styles, handles release in dependency order" {
    const input = @embedFile("../fixtures/eval/class-compiler-ir.mmd");
    const buffer = try t.allocator.dupe(u8, input);
    const doc = try expectOk(core.parse(run, buffer));
    @memset(buffer, 0);
    t.allocator.free(buffer);
    try t.expectEqualStrings(input, doc.inputBytes());
    const at = std.mem.indexOf(u8, input, "builds").?;
    var matches = doc.elementsAt(at);
    const rel = matches.next().?;
    const endpoints = rel.relation.?.ends;
    try t.expectEqualStrings("Parser", doc.elements()[endpoints[0].index()].key);
    try t.expectEqualStrings("Expr", doc.elements()[endpoints[1].index()].key);
    const short = doc.layout(run, .{ .columns = 40, .rows = 34 }).err;
    try t.expectEqual(core.Viewport{ .rows = 34 }, short.reason.no_fit);
    const layout = try expectOk(doc.layout(run, .{ .columns = 40, .rows = 35 }));
    doc.release();
    const frame = try expectOk(layout.render(run));
    defer frame.release();
    const second = try expectOk(layout.render(run));
    defer second.release();
    try t.expectEqual(layout.size(), frame.size());
    try t.expectEqual(core.Size{ .width = 39, .height = 35 }, layout.size());
    var found = false;
    for (frame.lines(), 0..) |line, y| if (std.mem.indexOf(u8, line.text, "builds")) |index| {
        const hits = layout.hitTest(.{ .x = width(line.text[0..index]), .y = y });
        try t.expect(hits.contains(rel.id));
        const element = layout.element(hits.ids[0]).?.element;
        try t.expect(element.ranges[0].contains(at));
        found = true;
    };
    try t.expect(found);
    layout.release();
    try compareFrames(frame, second);
    const ansi = try core.ansi.format(t.allocator, frame, .{ .palette = .truecolor });
    defer t.allocator.free(ansi);
    try t.expect(std.mem.indexOf(u8, ansi, "Front-end IR ownership model") != null);
    try t.expectEqualStrings("Front-end IR ownership model", frame.lines()[0].text);
    try t.expectEqualStrings("core", frame.styles()[0].classes[0]);
    try t.expectEqualStrings("core", frame.definitions()[0].name);
}

test "both cells of a wide participant name resolve to the same source after CRLF" {
    const src = "\xef\xbb\xbfsequenceDiagram\r\n  participant A as 客户\r\n  A->>B: OK";
    const doc = try expectOk(core.parse(run, src));
    defer doc.release();
    const layout = try expectOk(doc.layout(run, .{}));
    defer layout.release();
    var matches = doc.elementsAt(std.mem.indexOf(u8, src, "客户").?);
    const a = matches.next().?.id;
    for (2..6) |x| try t.expect(layout.hitTest(.{ .x = x, .y = 1 }).contains(a));
    try t.expectEqual(0, layout.hitTest(.{ .x = layout.size().width, .y = 1 }).ids.len);
    var regions = layout.element(a).?.regions;
    try t.expect(regions.next() != null);
}

test "independent panels pack in both axes and failures do not poison the model" {
    for ([_][]const u8{
        "classDiagram; class A; class B",
        "erDiagram; A; B",
        "flowchart TD; A; B",
        "flowchart LR; A; B",
    }) |input| {
        const doc = try expectOk(core.parse(run, input));
        defer doc.release();
        for ([_][2]usize{ .{ 5, 7 }, .{ 11, 3 } }) |dims| {
            const plan = try expectOk(doc.layout(run, .{ .columns = dims[0], .rows = dims[1] }));
            defer plan.release();
            try t.expectEqual(core.Size{ .width = dims[0], .height = dims[1] }, plan.size());
            try t.expect(doc.layout(run, .{ .columns = 5, .rows = 3 }).err.reason == .no_fit);
        }
    }
}

test "the travel axis constrains channels and changing height never drops a relationship" {
    const input = "flowchart BT; A & B & C & D & E & F & G & H --> S & T & U & V & W & X & Y & Z";
    const doc = try expectOk(core.parse(run, input));
    defer doc.release();
    const loose = try expectOk(doc.layout(run, .{}));
    defer loose.release();
    try t.expect(loose.size().height > 45);
    const tight = try expectOk(doc.layout(run, .{ .rows = 45 }));
    defer tight.release();
    try t.expect(tight.size().height <= 45);
    var links: usize = 0;
    for (doc.elements()) |item| if (item.relation != null) {
        var regions = tight.element(item.id).?.regions;
        try t.expect(regions.next() != null);
        links += 1;
    };
    try t.expectEqual(64, links);
    const too_short = doc.layout(run, .{ .columns = 200, .rows = 1 }).err;
    try t.expectEqual(core.Viewport{ .rows = 1 }, too_short.reason.no_fit);
}

test "height reflows independent state panels and reserves space for titles and ticks" {
    const input = "stateDiagram-v2; direction LR; state A; state B";
    const side = try expectOk(core.render(run, input, .{ .columns = 11, .rows = 3 }));
    defer side.release();
    try t.expectEqual(core.Size{ .width = 11, .height = 3 }, side.size());
    const vertical = try expectOk(core.render(run, "stateDiagram-v2; state A; state B", .{ .columns = 5, .rows = 7 }));
    defer vertical.release();
    try t.expectEqual(core.Size{ .width = 5, .height = 7 }, vertical.size());

    const tiled = try expectOk(core.render(run, "classDiagram; class A; class B; class C; class D", .{ .columns = 11, .rows = 7 }));
    defer tiled.release();
    try t.expectEqual(core.Size{ .width = 11, .height = 7 }, tiled.size());
    try t.expectEqualStrings("│ A │ │ B │", tiled.lines()[1].text);
    try t.expectEqualStrings("│ C │ │ D │", tiled.lines()[5].text);

    const src = "xychart-beta; title Sales; bar [1, 2, 3]";
    const chart = try expectOk(core.parse(run, src));
    defer chart.release();
    const plot = try expectOk(chart.layout(run, .{ .rows = 6 }));
    defer plot.release();
    const frame = try expectOk(plot.render(run));
    defer frame.release();
    try t.expectEqual(6, frame.size().height);
    var matches = chart.elementsAt(std.mem.indexOf(u8, src, "Sales").?);
    try t.expect(plot.hitTest(.{ .x = plot.size().width / 2, .y = 0 }).contains(matches.next().?.id));
    try t.expect(chart.layout(run, .{ .columns = 80, .rows = 5 }).err.reason.no_fit.rows == 5);
}

test "stage limits include output bytes, placement attempts and private working memory" {
    const src = "classDiagram; class 界";
    const doc = try expectOk(core.parse(run, src));
    defer doc.release();
    var limited = run;
    limited.limits.max_candidates = 0;
    try t.expectEqual(.candidates, doc.layout(limited, .{}).err.reason.limit_exceeded.resource);
    limited.limits.max_candidates = 1;
    const layout = try expectOk(doc.layout(limited, .{}));
    defer layout.release();
    const full = try expectOk(layout.render(run));
    defer full.release();
    var bytes: usize = 0;
    for (full.lines()) |line| bytes += line.text.len;
    limited.limits.max_output_bytes = bytes - 1;
    const short = layout.render(limited).err;
    try t.expectEqual(.render, short.stage);
    try t.expectEqual(.output_bytes, short.reason.limit_exceeded.resource);
    try t.expectEqual(bytes - 1, short.reason.limit_exceeded.maximum.?);
    limited.limits.max_output_bytes = bytes;
    const exact = try expectOk(layout.render(limited));
    defer exact.release();
    try compareFrames(full, exact);
    limited.limits.max_bytes = 0;
    try t.expectEqual(.memory_bytes, layout.render(limited).err.reason.limit_exceeded.resource);
    try t.expectEqual(.memory_bytes, doc.layout(limited, .{}).err.reason.limit_exceeded.resource);
    try t.expectEqual(.memory_bytes, core.parse(limited, src).err.reason.limit_exceeded.resource);
    limited = run;
    limited.limits.max_cells = 1;
    try t.expectEqual(.cells, doc.layout(limited, .{}).err.reason.limit_exceeded.resource);
    limited = run;
    limited.limits.max_search_steps = 0;
    const stopped = core.render(limited, "flowchart LR; A --> B", .{}).err;
    try t.expectEqual(.search_steps, stopped.reason.limit_exceeded.resource);
    try t.expect(layout.memory().peak > layout.memory().retained);
}

test "parse diagnostics distinguish source ranges, input errors and execution limits" {
    const src = "flowchart LR\nA -->";
    const invalid = core.parse(run, src).err;
    try t.expect(invalid.reason.invalid_syntax == .endpoint);
    try t.expectEqual(core.Range{ .start = src.len, .end = src.len }, invalid.range.?);
    try t.expect(core.parse(run, "pie\n\xff").err.reason == .invalid_utf8);
    try t.expect(core.parse(run, "pie\n\x1b").err.reason == .unsafe_text);
    try t.expect(core.parse(run, "flowchart LR; A --> B; click A \"//host\"").err.reason == .unsafe_link);
    for ([_][]const u8{
        "erDiagram; subgraph G; end; G ||--|| A : has",
        "flowchart LR; subgraph G; A; end; subgraph G; B; end",
    }) |source| {
        const failure = core.parse(run, source).err;
        try t.expect(failure.reason == .invalid_syntax);
        const range = failure.range.?;
        try t.expect(range.contains(std.mem.lastIndexOf(u8, source, "G;").?));
    }
    var flag = core.Cancel.init(true);
    const stopped = core.Run{ .allocator = t.allocator, .cancel = &flag };
    try t.expect(core.parse(stopped, src).err.reason == .cancelled);
    const doc = try expectOk(core.parse(run, "classDiagram; class A"));
    defer doc.release();
    try t.expect(doc.layout(stopped, .{}).err.reason == .cancelled);
    flag.store(false, .monotonic);
    const placement = try expectOk(doc.layout(stopped, .{}));
    defer placement.release();
    flag.store(true, .monotonic);
    try t.expect(placement.render(stopped).err.reason == .cancelled);
}

test "forward selectors refer to declarations and stay in source order" {
    const src = "flowchart LR; class A,B hot; subgraph G; A; end; subgraph H; A --> B; end; click A \"/path\"; style B fill:red";
    const doc = try expectOk(core.parse(run, src));
    defer doc.release();
    const layout = try expectOk(doc.layout(run, .{}));
    defer layout.release();
    for ([_][]const u8{ "A", "B" }, [_][]const u8{ "G", "H" }, [_][]const u8{ "A \"/path\"", "B fill" }) |key, scope, tail| {
        const offset = std.mem.indexOf(u8, src, key).?;
        var before = doc.elementsAt(offset);
        const entry = before.next().?;
        try t.expectEqualStrings(key, entry.key);
        try t.expectEqualStrings(scope, entry.scope);
        try t.expectEqual(offset, entry.ranges[0].start);
        var after = doc.elementsAt(std.mem.indexOf(u8, src, tail).?);
        try t.expectEqual(entry.id, after.next().?.id);
        try t.expect(layout.element(entry.id).?.visibility == .visible);
    }
}

test "normalized accessibility blocks still cover the original CRLF source" {
    const source = "\xef\xbb\xbfflowchart TD\r\n  accDescr {\r\n    A &amp;\r\n    B\r\n  }\r\n  A --> B";
    const doc = try expectOk(core.parse(run, source));
    defer doc.release();
    const layout = try expectOk(doc.layout(run, .{}));
    defer layout.release();
    const frame = try expectOk(layout.render(run));
    defer frame.release();
    const pos = std.mem.indexOf(u8, source, "&amp;").?;
    var at = doc.elementsAt(pos);
    const heading = at.next() orelse return error.LostDescription;
    try t.expectEqualStrings("accDescr", heading.key);
    const span = heading.ranges[0];
    try t.expectEqualStrings("accDescr {\r\n    A &amp;\r\n    B\r\n  }", source[span.start..span.end]);
    try t.expect(layout.hitTest(.{ .x = layout.size().width / 2, .y = 0 }).contains(heading.id));
    try t.expectEqualStrings("A & B", std.mem.trim(u8, frame.lines()[0].text, " "));
}

test "source intervals survive physical line joins, expanded edges and crossing hits" {
    const input = "flowchart LR\r\n  A[\"`alpha\r\n    乙`\"] & B --> C & D\r\n  linkStyle 1 stroke:red";
    const doc = try expectOk(core.parse(run, input));
    defer doc.release();
    var secondLine = doc.elementsAt(std.mem.indexOf(u8, input, "乙").?);
    try t.expectEqualStrings("A", secondLine.next().?.key);
    var selector = doc.elementsAt(std.mem.indexOf(u8, input, "1 stroke").?);
    const selected = selector.next().?.id;
    try t.expect(selector.next() == null);
    var matches = doc.elementsAt(std.mem.indexOf(u8, input, "-->").?);
    for ([_][]const u8{ "AC", "AD", "BC", "BD" }) |pair| {
        const edge = matches.next().?;
        try t.expectEqual(std.mem.eql(u8, pair, "AD"), edge.id == selected);
        const ends = edge.relation.?.ends;
        for (ends, pair) |id, ch| try t.expectEqualStrings(&.{ch}, doc.elements()[id.index()].key);
    }
    try t.expect(matches.next() == null);

    const product = try expectOk(core.parse(run, "classDiagram; A --> Y; B --> Z; A --> Z; B --> Y"));
    defer product.release();
    const layout = try expectOk(product.layout(run, .{}));
    defer layout.release();
    const frame = try expectOk(layout.render(run));
    defer frame.release();
    var crossed = false;
    for (frame.lines(), 0..) |row, y| if (std.mem.indexOf(u8, row.text, "╪")) |at| {
        const hits = layout.hitTest(.{ .x = width(row.text[0..at]), .y = y });
        try t.expectEqual(2, hits.ids.len);
        try t.expect(hits.ids[0] != hits.ids[1]);
        for (hits.ids) |id| {
            const element = layout.element(id) orelse return error.MissingOwner;
            try t.expect(element.element.kind == .relationship);
        }
        crossed = true;
    };
    try t.expect(crossed);
}

test "unequal build branches align at the join and keep the bypass caption on its own wire" {
    const graph =
        \\A[项目源码] --> B[构建脚本]
        \\B --> C[编译 server]
        \\B --> D[获取指定版本的 worker]
        \\D --> E[执行 prepare.sh]
        \\A -->|PROJECT_ROOT 指向当前项目根目录| E
        \\E --> F[修改临时副本的配置]
        \\F --> G[生成注册代码]
        \\G --> H[编译 worker]
        \\C --> I[打包]
        \\H --> I
        \\linkStyle 4 stroke:red
    ;
    // Declaring the other endpoint first mirrors the forced outside lane.
    inline for (.{ "TD", "BT" }, .{ "", "H\n" }) |dir, predeclare| {
        const input = "flowchart " ++ dir ++ "\n" ++ predeclare ++ graph;
        const doc = try expectOk(core.parse(run, input));
        defer doc.release();
        const layout = try expectOk(doc.layout(run, .{ .columns = 60, .rows = 45 }));
        defer layout.release();
        const frame = try expectOk(layout.render(run));
        defer frame.release();
        var matches = doc.elementsAt(std.mem.indexOf(u8, input, "PROJECT_ROOT").?);
        const bypass = matches.next().?.id;
        var captions: usize = 0;
        var tips: usize = 0;
        var aligned = false;
        for (frame.lines(), 0..) |line, y| {
            if (std.mem.indexOf(u8, line.text, "编译 server") != null) aligned = std.mem.indexOf(u8, line.text, "编译 worker") != null;
            tips += std.mem.count(u8, line.text, if (dir[0] == 'T') "▼" else "▲");
            try t.expect(std.mem.indexOf(u8, line.text, "╪") == null);
            for (line.spans) |span| if (span.role == .edgeLabel) {
                try t.expect(span.style != null);
                const hits = layout.hitTest(.{ .x = width(line.text[0..span.start]), .y = y });
                try t.expect(hits.contains(bypass));
                const expected = if (captions == 0) "PROJECT_ROOT" else "指向当前项目根目录";
                try t.expectEqualStrings(expected, line.text[span.start..span.end]);
                captions += 1;
            };
        }
        try t.expect(aligned);
        try t.expectEqual(10, tips);
        try t.expectEqual(2, captions);
        for (doc.elements()) |entry| if (entry.relation != null) {
            var segments = layout.element(entry.id).?.segments.?;
            var length: usize = 0;
            while (segments.next()) |seg| {
                try t.expect(if (dir[0] == 'T') seg.from.y <= seg.to.y else seg.from.y >= seg.to.y);
                length += @max(seg.from.y, seg.to.y) - @min(seg.from.y, seg.to.y);
            }
            try t.expect(length > 0);
        };
    }
}

test "a longer local caption wraps beside its own path without displacing a bypass" {
    const caption = "根据项目的配置修改依赖项";
    const chain = "; A --> B --> C -->";
    const rest = " D[配置临时副本] --> E; A -->|PROJECT_ROOT 指向当前项目根目录| C; linkStyle 2 stroke:red";
    inline for (.{ "TD", "BT" }) |dir| {
        const base = try expectOk(core.render(run, "flowchart " ++ dir ++ chain ++ rest, .{}));
        defer base.release();
        const src = "flowchart " ++ dir ++ chain ++ "|" ++ caption ++ "|" ++ rest;
        const doc = try expectOk(core.parse(run, src));
        defer doc.release();
        const layout = try expectOk(doc.layout(run, .{ .columns = base.size().width, .rows = base.size().height }));
        defer layout.release();
        const frame = try expectOk(layout.render(run));
        defer frame.release();
        var matches = doc.elementsAt(std.mem.indexOf(u8, src, caption).?);
        const local = matches.next().?.id;
        var offset: usize = 0;
        var tips: usize = 0;
        var bypass = false;
        for (frame.lines(), 0..) |line, y| {
            tips += std.mem.count(u8, line.text, if (dir[0] == 'T') "▼" else "▲");
            for (line.spans) |span| {
                if (span.role != .edgeLabel) continue;
                const part = line.text[span.start..span.end];
                if (span.style == null) {
                    if (std.mem.eql(u8, part, "PROJECT_ROOT")) bypass = true;
                    continue;
                }
                try t.expect(std.mem.startsWith(u8, caption[offset..], part));
                offset += part.len;
                const hits = layout.hitTest(.{ .x = width(line.text[0..span.start]), .y = y });
                try t.expect(hits.contains(local));
            }
        }
        try t.expectEqual(caption.len, offset);
        try t.expect(bypass);
        try t.expectEqual(5, tips);
    }
}

test "horizontal bypasses with labeled local branches stay inline, monotonic and crossing-free" {
    const graph =
        \\Ext["外部模块"]
        \\Cmd["cmd/app (package main)"]
        \\Pub["公开包 (根子目录 或 pkg/)"]
        \\Int["internal/ (私有实现)"]
        \\Cmd -->|"入口装配"| Pub
        \\Cmd -->|"入口装配"| Int
        \\Pub -->|"封装内部实现"| Int
        \\Ext -->|"允许导入"| Pub
        \\Ext -.->|"编译禁止"| Int
    ;
    inline for (.{ "LR", "RL" }, .{ "▶", "◄" }, .{ " ▶", "◄ " }) |dir, tip, bare_tip| {
        const doc = try expectOk(core.parse(run, "flowchart " ++ dir ++ "\n" ++ graph));
        defer doc.release();
        const elements = doc.elements();

        // Natural and wrapped widths use the guided lane layout with all labels embedded.
        for ([_]?usize{ null, 90 }) |cols| {
            const layout = try expectOk(doc.layout(run, .{ .columns = cols }));
            defer layout.release();
            const frame = try expectOk(layout.render(run));
            defer frame.release();
            if (cols) |limit| try t.expect(frame.size().width <= limit);

            var tips: usize = 0;
            var captions: usize = 0;
            for (frame.lines(), 0..) |line, y| {
                tips += std.mem.count(u8, line.text, tip);
                try t.expect(std.mem.indexOf(u8, line.text, "╪") == null);
                try t.expect(std.mem.indexOf(u8, line.text, "→") == null);
                try t.expect(std.mem.indexOf(u8, line.text, bare_tip) == null);
                for (line.spans) |span| if (span.role == .edgeLabel) {
                    const hits = layout.hitTest(.{ .x = width(line.text[0..span.start]), .y = y });
                    try t.expectEqual(1, hits.ids.len);
                    try t.expectEqual(.relationship, elements[hits.ids[0].index()].kind);
                    captions += 1;
                };
            }
            try t.expectEqual(5, tips);
            try t.expectEqual(5, captions);

            var bypasses: usize = 0;
            for (elements) |entry| if (entry.relation) |rel| {
                var segments = layout.element(entry.id).?.segments.?;
                var count_segs: usize = 0;
                while (segments.next()) |seg| {
                    try t.expect(if (dir[0] == 'L') seg.from.x <= seg.to.x else seg.from.x >= seg.to.x);
                    count_segs += 1;
                }
                try t.expect(count_segs > 0);
                // Both bypasses leave straight along their outer lanes and turn once at the target.
                if (std.mem.eql(u8, elements[rel.ends[1].index()].key, "Int") and
                    !std.mem.eql(u8, elements[rel.ends[0].index()].key, "Pub"))
                {
                    try t.expect(count_segs <= 3);
                    bypasses += 1;
                }
            };
            try t.expectEqual(2, bypasses);
        }

        // Between the natural guided width and the wrapped reflow threshold,
        // the general router still sorts horizontal ports so paths stay crossing-free.
        const natural = try expectOk(doc.layout(run, .{}));
        defer natural.release();
        const fallback = try expectOk(doc.layout(run, .{ .columns = natural.size().width - 1 }));
        defer fallback.release();
        const frame = try expectOk(fallback.render(run));
        defer frame.release();
        try t.expect(frame.size().width <= natural.size().width - 1);
        for (frame.lines()) |line| try t.expect(std.mem.indexOf(u8, line.text, "╪") == null);
        for (elements) |entry| if (entry.relation != null) {
            var segments = fallback.element(entry.id).?.segments.?;
            var count_segs: usize = 0;
            while (segments.next()) |seg| {
                try t.expect(if (dir[0] == 'L') seg.from.x <= seg.to.x else seg.from.x >= seg.to.x);
                count_segs += 1;
            }
            try t.expect(count_segs > 0);
        };
    }
}

test "every shared stem reports its own branches, in source order, after releasing the diagram" {
    for ([_][]const u8{ "flowchart LR; A --> B & C & D & E & F", "flowchart TD; A & B & C & D & E --> F" }) |input| {
        const doc = try expectOk(core.parse(run, input));
        const layout = try expectOk(doc.layout(run, .{}));
        doc.release();
        defer layout.release();
        var largest: usize = 0;
        const size = layout.size();
        for (0..size.height) |y| for (0..size.width) |x| {
            const hits = layout.hitTest(.{ .x = x, .y = y });
            if (hits.role != .edge) continue;
            var last: ?core.Id = null;
            for (hits.ids) |id| {
                if (last) |prev| try t.expect(prev.index() < id.index());
                const entry = layout.element(id).?;
                try t.expectEqual(.relationship, entry.element.kind);
                var regions = entry.regions;
                while (regions.next()) |region| {
                    const r = region.rect;
                    if (r.y == y and r.x <= x and x < r.x + r.width) break;
                } else return error.MissingBranchRegion;
                last = id;
            }
            try t.expect(hits.ids.len != 0);
            largest = @max(hits.ids.len, largest);
        };
        try t.expectEqual(5, largest);
    }
}

test "transitions across a state frame keep their captions beside exclusive wires" {
    const src = @embedFile("../fixtures/state-cross-scopes.mmd");
    const doc = try expectOk(core.parse(run, src));
    defer doc.release();
    const layout = try expectOk(doc.layout(run, .{ .columns = 20, .rows = 16 }));
    defer layout.release();
    const frame = try expectOk(layout.render(run));
    defer frame.release();
    for ([_][]const u8{ "run", "enter", "leave" }) |label| {
        var matches = doc.elementsAt(std.mem.indexOf(u8, src, label).?);
        const id = matches.next().?.id;
        for (frame.lines(), 0..) |line, y| {
            const at = std.mem.indexOf(u8, line.text, label) orelse continue;
            const x = width(line.text[0..at]);
            const hits = layout.hitTest(.{ .x = x, .y = y });
            try t.expect(hits.role == .edgeLabel and hits.contains(id));
            for ([_]usize{ x -| 1, x + width(label) }) |col| {
                const wire = layout.hitTest(.{ .x = col, .y = y });
                if (wire.role == .edge and wire.ids.len == 1 and wire.contains(id)) break;
            } else return error.DetachedCaption;
            break;
        } else return error.MissingCaption;
    }
}

test "trying inline state captions cannot make a tight viewport lose a relationship" {
    const src = "stateDiagram-v2; state Work {; A --> B : run; }; Y --> C : in; B --> Y : out; Y --> A : stop; A --> Z; B --> X : out";
    const frame = try expectOk(core.render(run, src, .{ .columns = 18, .rows = 26 }));
    defer frame.release();
    var outputs: usize = 0;
    for (frame.lines()) |line| for (line.spans) |span| {
        if (span.role == .edgeLabel and std.mem.eql(u8, line.text[span.start..span.end], "out")) outputs += 1;
    };
    try t.expectEqual(2, outputs);
}

test "scoped state references and channel frames are real geometry, not phantom nodes" {
    const input = @embedFile("../fixtures/eval/state-order-lifecycle.mmd");
    const doc = try expectOk(core.parse(run, input));
    defer doc.release();
    const plan = try expectOk(doc.layout(run, .{ .columns = 30 }));
    defer plan.release();
    const art = try expectOk(plan.render(run));
    defer art.release();
    for (art.lines()) |line| {
        for (line.spans) |span| {
            if (span.role != .edge) continue;
            try t.expect(std.mem.indexOf(u8, line.text[span.start..span.end], "╪") == null);
        }
    }
    var packed_id: ?core.Id = null;
    var occurrences = std.mem.splitSequence(u8, input, "Packed");
    while (occurrences.next()) |_| {
        const end = occurrences.index orelse break;
        var found = doc.elementsAt(end - 1);
        while (found.next()) |entry| {
            if (entry.kind != .node) continue;
            try t.expectEqualStrings("Warehouse", entry.scope);
            if (packed_id) |prior| try t.expectEqual(prior, entry.id);
            packed_id = entry.id;
            break;
        } else return error.MissingState;
    }
    try t.expect(packed_id != null);
    const scoped = try expectOk(core.parse(run, @embedFile("../fixtures/eval/flow-dense-bipartite-scoped.mmd")));
    defer scoped.release();
    const layout = try expectOk(scoped.layout(run, .{}));
    defer layout.release();
    for (scoped.elements()) |element| {
        var regions = layout.element(element.id).?.regions;
        const region = regions.next() orelse return error.MissingGeometry;
        try t.expect(layout.hitTest(.{ .x = region.rect.x, .y = region.rect.y }).contains(element.id));
    }
}

test "concurrent reflow and rasterization share no mutable placements" {
    if (@import("builtin").single_threaded) return error.SkipZigTest;
    const input = @embedFile("../fixtures/eval/class-compiler-ir.mmd");
    const doc = try expectOk(core.parse(run, input));
    defer doc.release();
    const plan = try expectOk(doc.layout(run, .{}));
    defer plan.release();
    const Worker = struct {
        fn check(diagram: *core.Diagram, wide: *core.Layout, cols: usize, expected: usize, result: *anyerror!void) void {
            result.* = execute(diagram, wide, cols, expected);
        }
        fn execute(diagram: *core.Diagram, wide: *core.Layout, cols: usize, expected: usize) !void {
            const local = core.Run{ .allocator = std.heap.page_allocator };
            for (0..8) |_| {
                const resized = try expectOk(diagram.render(local, .{ .columns = cols }));
                defer resized.release();
                try t.expectEqual(expected, resized.size().width);
                const original = try expectOk(wide.render(local));
                defer original.release();
                try t.expectEqual(69, original.size().width);
                try t.expectEqualStrings("core", original.styles()[0].classes[0]);
            }
        }
    };
    var result: anyerror!void = undefined;
    const thread = try std.Thread.spawn(.{}, Worker.check, .{ doc, plan, 40, 39, &result });
    {
        defer thread.join();
        try Worker.execute(doc, plan, 60, 57);
    }
    try result;
}

fn renderWithFailures(a: std.mem.Allocator, input: []const u8, columns: usize) !void {
    const result = try expectOk(core.render(.{ .allocator = a }, input, .{ .columns = columns }));
    defer result.release();
}

test "each failing allocation releases owned, provisional and temporary memory" {
    try t.checkAllAllocationFailures(t.allocator, renderWithFailures, .{ @embedFile("../fixtures/eval/class-compiler-ir.mmd"), 40 });
    try t.checkAllAllocationFailures(t.allocator, renderWithFailures, .{ "flowchart LR; A --> B & C & D & E & F", 80 });
    try t.checkAllAllocationFailures(t.allocator, renderWithFailures, .{ @embedFile("../fixtures/flow-multi-scoped.mmd"), 120 });
}
