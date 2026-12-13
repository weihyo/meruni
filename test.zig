const std = @import("std");
const testing = std.testing;
const common = @import("src/common.zig");
const check = @import("tests/picture.zig");
const meruni = @import("src/meruni.zig");
const width = @import("src/width.zig");
const Str = []const u8;

test {
    _ = @import("tests/rejections.zig");
    _ = @import("tests/semantics.zig");
    _ = @import("tests/topology.zig");
    _ = @import("tests/core.zig");
}

test "grapheme widths, not scalar count or UTF-8 length, determine layout width" {
    for ([_]Str{ "ñ", "é", "か", "👩‍💻", "🇯🇵", "1️⃣", "a\u{200b}b" }, [_]usize{ 1, 1, 2, 2, 2, 2, 2 }) |s, n| {
        try testing.expectEqual(n, width.width(s));
    }
}

test "rejected input cannot emit a partial diagram or an active link" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src = "flowchart LR; A --> B; ";
    for ([_]Str{ "click A \"javascript:alert(1)\"", "click A \"//example.test\"", "link A \"https://host/<bad>\"" }) |suffix| try check.reject(.unsafe_link, try std.mem.concat(a, u8, &.{ src, suffix }), .{});
    for ([_]Str{ "click A call f \"https://example.test\"", "classDef __proto__ fill:red", "classDef valid constructor:red", "class A prototype" }) |suffix| try check.reject(.invalid_syntax, try std.mem.concat(a, u8, &.{ src, suffix }), .{});
    try check.reject(.unresolved_reference, src ++ "click C \"/docs\"", .{});
    try check.reject(.unsafe_text, "mindmap\nA\x1b", .{});
    try check.reject(.unsafe_text, "mindmap\nx(&#x202e;)", .{});
    try check.reject(.invalid_utf8, "mindmap\n\xff", .{});
    try check.reject(.limit_exceeded, &@as([4097]u8, @splat('A')), .{});
    try check.reject(.no_fit, "graph LR; A[客户端] -->|请求| B[服务端]", .{ .columns = 25 });
}

test "metadata targets node identities even when their labels match" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const r = try check.picture(arena.allocator(), "flowchart LR; A[同名]:::hot --> B[同名]; click A \"/a\"; classDef hot fill:red; classDef hot stroke:blue", .{});
    defer r.release();
    var hits: usize = 0;
    for (r.styled) |m| {
        const span = m;
        try testing.expectEqualStrings("/a", m.href.?);
        if (std.mem.eql(u8, @tagName(span.role), "text")) hits += 1;
    }
    try testing.expectEqual(1, hits);
    try testing.expectEqual(2, r.frame.definitions()[0].properties.len);
}

test "a quoted mindmap label retains comment markers; unquoted comments stop the line" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const r = try check.picture(arena.allocator(), "mindmap\n Root\n   a[\"Do not render %% this\"] %% ignored", .{});
    defer r.release();
    try testing.expectEqualStrings("└── Do not render %% this", r.lines[1]);
    try testing.expectEqual(25, r.width);
}

test "parallel state regions can declare distinct states with the same ID" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const r = try check.picture(arena.allocator(), "stateDiagram-v2\nstate Work {\n state \"Left\" as A\n --\n state \"Right\" as A\n}", .{});
    defer r.release();
    const text = try std.mem.join(arena.allocator(), "\n", r.lines);
    try testing.expect(std.mem.find(u8, text, "Left") != null and std.mem.find(u8, text, "Right") != null);
}

test "all 64 edges must survive a dense two-rank channel in every direction" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    for ([_]Str{ "LR", "RL", "TD", "BT" }, [_]Str{ "▶", "◄", "▼", "▲" }) |dir, tip| {
        _ = arena.reset(.free_all);
        const src = try std.fmt.allocPrint(arena.allocator(), "flowchart {s}\nA & B & C & D & E & F & G & H --> S & T & U & V & W & X & Y & Z", .{dir});
        const r = try check.picture(arena.allocator(), src, .{});
        defer r.release();
        var count: usize = 0;
        for (r.lines) |line| count += std.mem.count(u8, line, tip);
        try testing.expectEqual(64, count);
    }
}

test "a render enforces custom input and cell limits" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src = "graph LR; A --> B";
    try check.reject(.limit_exceeded, src, .{
        .limits = .{ .max_input_bytes = src.len - 1 },
    });
    try check.reject(.limit_exceeded, src, .{
        .limits = .{ .max_cells = 4 },
    });
    const ok = try check.picture(a, src, .{
        .limits = .{ .max_input_bytes = src.len, .max_cells = 1024 },
    });
    defer ok.release();
    try testing.expect(ok.width > 0);
}

test "a previous visible style cannot satisfy an empty layout" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var parser = common.Parser.init(a, "", .{});
    try parser.classes("A", "hot");
    var work = common.Work{ .a = a, .remaining = 0 };
    var ctx = common.Ctx{ .a = a, .cols = 80, .styles = parser.styles.items, .work = &work };
    var g = try common.Grid.init(&ctx, 4, 1);
    g.write(0, 0, "node", .text);
    g.mark(&ctx, "A", 0, 0, 4, 1);
    try g.validate(&ctx);
    const blank = try common.Grid.init(&ctx, 4, 1);
    try testing.expectError(error.LayoutUnsupported, blank.validate(&ctx));
}

fn stripSgr(a: std.mem.Allocator, input: Str) !Str {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < input.len) {
        if (input[i] == 0x1b) {
            try testing.expect(i + 1 < input.len and input[i + 1] == '[');
            i += 2;
            while (i < input.len and ((input[i] >= '0' and input[i] <= '9') or input[i] == ';')) : (i += 1) {}
            try testing.expect(i < input.len and input[i] == 'm');
            i += 1;
            continue;
        }
        try out.append(a, input[i]);
        i += 1;
    }
    return out.items;
}

test "ansi formatter emits only safe SGR sequences, honors hex class colors, and strips back to plain lines" {
    try testing.expectEqual(@as(?meruni.ansi.Rgb, .{ 0xcc, 0x33, 0x33 }), meruni.ansi.parseHexRgb("#c33"));
    try testing.expectEqual(@as(?meruni.ansi.Rgb, .{ 0x12, 0xab, 0x34 }), meruni.ansi.parseHexRgb(" #12Ab34 "));
    try testing.expectEqual(@as(?meruni.ansi.Rgb, .{ 220, 38, 38 }), meruni.ansi.parseColor("red"));
    try testing.expectEqual(@as(?meruni.ansi.Rgb, .{ 37, 99, 235 }), meruni.ansi.parseColor(" BLUE "));
    for ([_]Str{ "", "#12", "#12345", "#gggggg", "chartreuse", "#123\x1b[31m" }) |bad_color| {
        try testing.expectEqual(@as(?meruni.ansi.Rgb, null), meruni.ansi.parseColor(bad_color));
    }

    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src =
        \\flowchart LR
        \\A[Client] -->|req| B[Server]
        \\classDef hot stroke:red,color:#00aa55
        \\class A hot
    ;
    const res = try check.picture(a, src, .{});
    defer res.release();
    const plain = try std.mem.join(a, "\n", res.lines);

    for ([_]meruni.ansi.Palette{ .standard, .truecolor }) |palette| {
        const colored = try meruni.ansi.format(a, res.frame, .{ .palette = palette });
        try testing.expect(std.mem.find(u8, colored, "\x1b[") != null);
        try testing.expect(std.mem.find(u8, colored, "\x1b[38;2;220;38;38m") != null);
        try testing.expect(std.mem.find(u8, colored, "\x1b[38;2;0;170;85m") != null);
        try testing.expectEqualStrings(plain, try stripSgr(a, colored));
    }
}

fn fuzzRenderOne(_: void, smith: *testing.Smith) !void {
    var buf: [512]u8 = undefined;
    const len = smith.slice(&buf);
    const input = buf[0..len];
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const res = switch (meruni.render(.{ .allocator = testing.allocator, .limits = .{ .max_search_steps = 100_000, .max_cells = 16_384 } }, input, .{})) {
        .ok => |frame| frame,
        .err => |failure| {
            try testing.expect(failure.reason != .internal_error);
            return;
        },
    };
    defer res.release();
    const rows = try a.alloc(Str, res.lines().len);
    for (res.lines(), rows) |line, *row| {
        row.* = line.text;
        try testing.expect(width.width(line.text) <= res.size().width);
        var cursor: usize = 0;
        for (line.spans) |span| {
            try testing.expectEqual(cursor, span.start);
            cursor = span.end;
        }
        try testing.expectEqual(line.text.len, cursor);
    }
    const plain = try std.mem.join(a, "\n", rows);
    const colored = try meruni.ansi.format(a, res, .{});
    try testing.expectEqualStrings(plain, try stripSgr(a, colored));
}

test "fuzz renderer across all 11 diagram families without panics or invariant violations" {
    try testing.fuzz({}, fuzzRenderOne, .{
        .corpus = &.{
            "flowchart LR\nA[Client] -->|req| B[Server]",
            "sequenceDiagram\nautonumber 10 5\nA->>+B: ping\nB-->>-A: pong",
            "stateDiagram-v2\nstate S {\n A --> B\n}\nB --> C",
            "classDiagram\nclass A~T~ { +int x }\nA \"1\" --> \"*\" B : uses",
            "erDiagram\nUSER ||--o{ ORDER : places",
            "pie showData\n\"A\": 60\n\"B\": 40",
            "mindmap\n  root(((Top)))\n    Hello (world)",
            "timeline\ntitle Plan\n2025 : Ship",
            "gitGraph BT\ncommit\nbranch f\ncommit\ncheckout main\nmerge f",
            "gantt\nA :done, a, 2026-04-01, 5d\nB :after a, 3d",
            "xychart-beta\nx-axis [a, b]\nbar [10, 20]\nline [15, 25]",
        },
    });
}
