const std = @import("std");
const t = std.testing;
const check = @import("picture.zig");
const Str = []const u8;

fn count(art: check.Picture, symbol: Str) usize {
    var sum: usize = 0;
    for (art.lines) |row| sum += std.mem.count(u8, row, symbol);
    return sum;
}

fn same(a: std.mem.Allocator, compact: Str, expanded: Str) !void {
    const left = try check.picture(a, compact, .{});
    defer left.release();
    const right = try check.picture(a, expanded, .{});
    defer right.release();
    try t.expectEqualDeep(right.frame.view(), left.frame.view());
}

test "chains, feedback and self-loops preserve direction and endpoint count" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]Str{ "LR", "RL", "TD", "BT", "TB" }, [_]Str{ "▶", "◄", "▼", "▲", "▼" }, [_]Str{ "◄", "▶", "▲", "▼", "▲" }) |dir, tip, back| {
        _ = arena.reset(.free_all);
        const prefix = try std.fmt.allocPrint(a, "graph {s}; ", .{dir});
        const chain = try check.picture(a, try std.mem.concat(a, u8, &.{ prefix, "Fetch --> Normalize --> Store; Store --- Archive" }), .{});
        defer chain.release();
        try t.expectEqual(2, count(chain, tip));
        for ([_]Str{ "Fetch", "Normalize", "Store", "Archive" }) |name| try t.expectEqual(1, count(chain, name));
        const pair = try check.picture(a, try std.mem.concat(a, u8, &.{ prefix, "A --> B --> A" }), .{});
        defer pair.release();
        try t.expectEqual(1, count(pair, tip));
        try t.expectEqual(1, count(pair, back));
        const loop = try check.picture(a, try std.mem.concat(a, u8, &.{ prefix, "A --> A" }), .{});
        defer loop.release();
        try t.expectEqual(1, count(loop, tip));
        const compact = try std.mem.concat(a, u8, &.{ prefix, "A & B --> C & D" });
        try same(a, compact, try std.mem.concat(a, u8, &.{ prefix, "A; B; C; D; A --> C; A --> D; B --> C; B --> D" }));
        const product = try check.picture(a, compact, .{});
        defer product.release();
        try t.expectEqual(4, count(product, tip));
        try t.expect(count(product, "╪") > 0);
    }
}

test "grouped endpoints expand in order, including reversed and cross-scope links" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try same(a, "flowchart; A-->B", "flowchart TD; A-->B");
    try same(a, "flowchart LR; A[\"a & b\"] & Bee(bee) -->|\"x & y\"| C & D --> Echo", "flowchart LR; A[\"a & b\"]; Bee(bee); C; D; Echo; A -->|\"x & y\"| C; A -->|\"x & y\"| D; Bee -->|\"x & y\"| C; Bee -->|\"x & y\"| D; C --> Echo; D --> Echo");
    try same(a, "flowchart TD; A & B <-- C & D; C & D ==> E", "flowchart TD; A; B; C; D; E; C --> A; D --> A; C --> B; D --> B; C ==> E; D ==> E");
    try same(a, "flowchart TD; subgraph Box; In --> X & Y; end; X & Y --> Out", "flowchart TD; subgraph Box; In --> X; In --> Y; end; X --> Out; Y --> Out");
}

fn verifyDagEdgeDrawn(a: std.mem.Allocator, art: check.Picture, from_ch: u21, to_ch: u21) !void {
    const h = art.lines.len;
    const w = art.width;
    const grid = try a.alloc([]u21, h);
    var from_box: ?[4]usize = null; // x, y, bw, bh
    var to_box: ?[4]usize = null;
    for (grid, art.lines) |*row, line| {
        const vals = try a.alloc(u21, w);
        @memset(vals, ' ');
        var it = (try std.unicode.Utf8View.init(line)).iterator();
        var x: usize = 0;
        while (it.nextCodepoint()) |cp| : (x += 1) {
            if (x < w) vals[x] = cp;
        }
        row.* = vals;
    }
    for (1..h - 1) |y| {
        const vals = grid[y];
        for (vals, 0..) |cp, cx| {
            if (cp != from_ch and cp != to_ch) continue;
            if (cx == 0 or cx + 1 >= w or vals[cx - 1] != ' ' or vals[cx + 1] != ' ') continue;
            var lx = cx;
            while (lx > 0 and (vals[lx] == ' ' or lx == cx)) lx -= 1;
            var rx = cx;
            while (rx + 1 < w and (vals[rx] == ' ' or rx == cx)) rx += 1;
            if ((vals[lx] != '│' and vals[lx] != '├' and vals[lx] != '┤') or (vals[rx] != '│' and vals[rx] != '├' and vals[rx] != '┤')) continue;
            var top = y;
            while (top > 0 and grid[top][lx] != '┌') top -= 1;
            if (grid[top][lx] != '┌' or grid[top][rx] != '┐') continue;
            if (cp == from_ch) from_box = .{ lx, top, rx - lx + 1, 3 };
            if (cp == to_ch) to_box = .{ lx, top, rx - lx + 1, 3 };
        }
    }
    // Locate exact bottom border row of from_box after full grid is built.
    const fb = from_box orelse return error.MissingNode;
    const tb = to_box orelse return error.MissingNode;
    var fbot = fb[1] + 1;
    while (fbot < h and grid[fbot][fb[0]] != '└') fbot += 1;
    try t.expect(fbot < h);

    // Follow only edge spans; a box border cannot bridge two unrelated paths.
    const mask = try a.alloc(u4, w * h);
    @memset(mask, 0);
    for (art.rows, 0..) |row, y| {
        var x: usize = 0;
        for (row.spans) |span| {
            var it = (try std.unicode.Utf8View.init(row.text[span.start..span.end])).iterator();
            while (it.nextCodepoint()) |cp| : (x += 1) {
                if (!std.mem.eql(u8, @tagName(span.role), "edge")) continue;
                mask[y * w + x] = switch (cp) {
                    '─' => 5,
                    '│' => 10,
                    '┌' => 3,
                    '┐' => 6,
                    '┘' => 12,
                    '└' => 9,
                    '┬' => 7,
                    '┤' => 14,
                    '┴' => 13,
                    '├' => 11,
                    '┼', '╪' => 15,
                    '▼' => 8,
                    else => 0,
                };
            }
        }
    }
    const seen = try a.alloc(u4, w * h);
    @memset(seen, 0);
    var queue: std.ArrayList(usize) = .empty;
    for (fb[0]..fb[0] + fb[2]) |x| {
        if (grid[fbot][x] == '┬' and fbot + 1 < h) try queue.append(a, ((fbot + 1) * w + x) * 4 + 1);
    }
    while (queue.pop()) |state| {
        const i = state / 4;
        const d: u2 = @truncate(state);
        const back = @as(u4, 1) << (d ^ 2);
        if (mask[i] & back == 0 or seen[i] & back != 0) continue;
        seen[i] |= back;
        const x = i % w;
        const y = i / w;
        const cp = grid[y][x];
        if (cp == '▼' and y + 1 == tb[1] and x > tb[0] and x + 1 < tb[0] + tb[2]) return;
        for (0..4) |dir| {
            if (dir == d ^ 2 or (cp == '╪' and dir != d) or mask[i] & (@as(u4, 1) << @intCast(dir)) == 0) continue;
            const next = switch (dir) {
                0 => if (x + 1 < w) i + 1 else continue,
                1 => if (y + 1 < h) i + w else continue,
                2 => if (x > 0) i - 1 else continue,
                else => if (y > 0) i - w else continue,
            };
            try queue.append(a, next * 4 + dir);
        }
    }
    return error.DroppedEdge;
}

test "class ports stay straight as members wrap without losing types or styles" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const source = @embedFile("../fixtures/eval/class-compiler-ir.mmd");
    for ([_]usize{ 80, 68, 60, 50, 40 }) |cols| {
        _ = arena.reset(.free_all);
        const page = try check.picture(a, source, .{ .columns = cols });
        defer page.release();
        try t.expect(page.width <= cols);
        const fit = try check.picture(a, source, .{ .columns = page.width });
        defer fit.release();
        try t.expectEqualDeep(page.frame.view(), fit.frame.view());
        for (page.rows) |row| for (row.spans) |span| {
            if (!std.mem.eql(u8, @tagName(span.role), "edge")) continue;
            var it = (try std.unicode.Utf8View.init(row.text[span.start..span.end])).iterator();
            while (it.nextCodepoint()) |ch| try t.expect(ch == '│' or ch == '△' or ch == '▼' or ch == '◇');
        };
        try t.expectEqual(2, count(page, "0..*"));
        for ([_]Str{ "△", "▼", "◇", "builds", "binds", "extends", "pure AST nodes", "Map<String,List<Expr>>", "String src)", "scopes", "resolve(String key)" }) |text|
            try t.expectEqual(1, count(page, text));
        var styled: usize = 0;
        for (page.styled) |meta| {
            const span = meta;
            if (!std.mem.eql(u8, @tagName(span.role), "title")) continue;
            try t.expect(std.mem.eql(u8, span.text, "Parser") or std.mem.eql(u8, span.text, "TypeEnv"));
            try t.expectEqualStrings("core", meta.classes[0]);
            styled += 1;
        }
        try t.expectEqual(2, styled);
    }
    const narrow = try check.picture(a, source, .{ .columns = 50 });
    defer narrow.release();
    const limited = try check.picture(a, source, .{ .limits = .{ .max_cells = narrow.width * narrow.lines.len } });
    defer limited.release();
    try t.expectEqualDeep(narrow.frame.view(), limited.frame.view());
}

test "plugin dependencies keep both directions on the trunk and separate the loop from the return" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const source = @embedFile("../fixtures/eval/class-plugin-architecture-lr.mmd");
    for ([_]Str{ "LR", "RL", "TD", "BT" }, [_]Str{ "▶", "◄", "▼", "▲" }) |dir, forward| {
        _ = arena.reset(.free_all);
        const input = try std.mem.replaceOwned(u8, a, source, "LR", dir);
        const art = try check.picture(a, input, .{ .columns = 80 });
        defer art.release();
        try t.expectEqual(0, count(art, "╪"));
        try t.expectEqual(2, count(art, forward));
        for ([_]Str{ "◆", "◇", "0..1", "owns", "loads", "wraps", "routes", "depends", "notifies" }) |text| try t.expectEqual(1, count(art, text));
        try t.expectEqual(2, count(art, "0..*"));
        if (dir[0] == 'L' or dir[0] == 'R') {
            try t.expectEqual(1, count(art, "◄─ routes ─▶"));
            try t.expectEqual(1, count(art, "╌ notifies ╌"));
            try t.expectEqual(1, count(art, "─ depends ─"));
        }
    }
}

test "a shortcut bypasses the chain without masking a bidirectional dotted stroke" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const art = try check.picture(a, "classDiagram; A --> B; B <..> C; C --> D; A --> D : skip", .{});
    defer art.release();
    try verifyDagEdgeDrawn(a, art, 'A', 'B');
    try verifyDagEdgeDrawn(a, art, 'C', 'D');
    try t.expectEqual(1, count(art, "skip"));
    try t.expectEqual(1, count(art, "▲"));
    try t.expectEqual(3, count(art, "▼"));
    try t.expect(count(art, "╎") > 0);
    try t.expectEqual(0, count(art, "╪"));
}

test "class fanout keeps outer bends clear of the inner branches" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const art = try check.picture(a, "classDiagram; A --> B; A --> C; A --> D; A --> E; A --> F", .{});
    defer art.release();
    try t.expectEqual(0, count(art, "╪"));
    for ("BCDEF") |to| try verifyDagEdgeDrawn(a, art, 'A', to);
}

test "class wires cross without joining in all four directions" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]Str{ "TD", "BT", "LR", "RL" }) |dir| {
        const source = try std.fmt.allocPrint(a, "classDiagram; direction {s}; A --> Y; B --> Z; A --> Z; B --> Y", .{dir});
        const product = try check.picture(a, source, .{});
        defer product.release();
        try verifyProduct(a, product, dir, 2);
    }
}

test "inheritance ranks by parent, not declaration order or operator spelling" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]Str{ "TD", "BT", "LR", "RL" }, [_]Str{ "△", "▽", "◁", "▷" }) |dir, triangle| {
        const prefix = try std.fmt.allocPrint(a, "classDiagram; direction {s}; class A; class B; class Parent; ", .{dir});
        const src = try std.mem.concat(a, u8, &.{ prefix, "A \"child\" ..|> \"base\" Parent : 实现; Parent <|-- B" });
        try same(a, src, try std.mem.concat(a, u8, &.{ prefix, "Parent <|-- B; Parent \"base\" <|.. \"child\" A : 实现" }));
        const art = try check.picture(a, src, .{});
        defer art.release();
        try t.expectEqual(2, count(art, triangle));
        for ([_]Str{ "child", "base", "实现" }) |text| try t.expectEqual(1, count(art, text));
    }
}

test "class rails nest parallel and return paths without crossing a self-loop" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]Str{ "TD", "BT", "LR", "RL" }, [_]Str{ "◄", "◄", "▲", "▲" }) |dir, arrow| {
        const source = try std.fmt.allocPrint(a, "classDiagram; direction {s}; class A; class B; class C; class D; A --> C; B --> D; B \"one\" ..> \"many\" D : copies; D --> B; A --> A; C --> D", .{dir});
        const art = try check.picture(a, source, .{});
        defer art.release();
        try t.expectEqual(0, count(art, "╪"));
        try t.expectEqual(6, count(art, arrow));
        for ([_]Str{ "one", "many", "copies" }) |label| try t.expectEqual(1, count(art, label));
        if (dir[1] == 'R' or dir[1] == 'L') try t.expectEqual(1, count(art, "╌ copies ╌"));
    }
}

test "a disconnected class cycle cannot drop nodes from the rail fallback" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const art = try check.picture(arena.allocator(), "classDiagram; class C; class A; class B; B --> C; A --> A", .{});
    defer art.release();
    for ([_]Str{ "A", "B", "C" }) |name| try t.expectEqual(1, count(art, name));
    try t.expectEqual(2, count(art, "◄"));
}

test "128 DAGs either keep all directed edges or fail explicitly" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const nodes = "ABCDE";
    var routed: usize = 0;
    for (0..128) |n| {
        _ = arena.reset(.free_all);
        const a = arena.allocator();
        const bits: u10 = @truncate(n * 147);
        var source: std.ArrayList(u8) = .empty;
        try source.appendSlice(a, "flowchart TD; A; B; C; D; E;");
        var mask: u16 = 1;
        for (nodes, 0..) |from, i| {
            for (nodes[i + 1 ..]) |to| {
                if (bits & mask != 0) try source.print(a, "{c} --> {c};", .{ from, to });
                mask <<= 1;
            }
        }
        const result = check.picture(a, source.items, .{}) catch |err| switch (err) {
            error.LayoutUnsupported => continue,
            else => return err,
        };
        defer result.release();
        var check_mask: u16 = 1;
        for (nodes, 0..) |from, i| {
            for (nodes[i + 1 ..]) |to| {
                if (bits & check_mask != 0) try verifyDagEdgeDrawn(a, result, from, to);
                check_mask <<= 1;
            }
        }
        routed += 1;
    }
    try t.expect(routed >= 124);
}

// Test the drawing, independently of the router. All labels in this fixture
// occupy one cell. At a crossing each wire must continue straight through.
const Cells = []const []const u21;

fn port(cells: Cells, x: usize, y: usize, left: bool) !u21 {
    var top = y;
    var bottom = y;
    const upper: u21 = if (left) '┌' else '┐';
    const lower: u21 = if (left) '└' else '┘';
    while (top > 0 and cells[top][x] != upper) top -= 1;
    while (bottom + 1 < cells.len and cells[bottom][x] != lower) bottom += 1;
    try t.expectEqual(upper, cells[top][x]);
    try t.expectEqual(lower, cells[bottom][x]);
    const row = cells[(top + bottom) / 2];
    for (1..3) |offset| {
        const glyph = row[if (left) x + offset else x - offset];
        if (glyph != ' ') return glyph;
    }
    return error.MissingNode;
}

fn trace(cells: Cells, start_x: usize, start_y: usize) !u21 {
    var x = start_x;
    var y = start_y;
    var direction: u2 = 0;
    for (0..cells.len * cells[0].len) |_| {
        switch (direction) {
            0 => x += 1,
            1 => y += 1,
            2 => x -%= 1,
            3 => y -%= 1,
        }
        try t.expect(y < cells.len and x < cells[y].len);
        const turns: u4 = switch (cells[y][x]) {
            '╪' => continue,
            '─' => 0b0101,
            '│' => 0b1010,
            '┌' => 0b0011,
            '┐' => 0b0110,
            '└' => 0b1001,
            '┘' => 0b1100,
            '▶' => {
                try t.expectEqual(0, direction);
                try t.expectEqual(@as(u21, '│'), cells[y][x + 1]);
                return port(cells, x + 1, y, true);
            },
            else => return error.BrokenWire,
        };
        const incoming = @as(u4, 1) << (direction ^ 2);
        try t.expect(turns & incoming != 0);
        direction = @intCast(@ctz(turns ^ incoming));
    }
    return error.CyclicWire;
}

test "connectivity check detects a broken wire even if the tip is still present" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var art = try check.picture(a, "flowchart TD; A --> B", .{});
    defer art.release();
    try verifyDagEdgeDrawn(a, art, 'A', 'B');
    const rows = try a.dupe(@TypeOf(art.rows[0]), art.rows);
    for (rows) |*row| {
        const cells = try a.dupe(@TypeOf(row.spans[0]), row.spans);
        for (cells) |*span| if (span.role == .edge and std.mem.eql(u8, row.text[span.start..span.end], "│")) {
            span.role = .none;
        };
        row.spans = cells;
    }
    art.rows = rows;
    try t.expectEqual(1, count(art, "▼"));
    try t.expectError(error.DroppedEdge, verifyDagEdgeDrawn(a, art, 'A', 'B'));
}

test "a labeled bypass clears both ports on minimum-width boxes" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // A sibling source forces the lane onto the left of the chain.
    const art = try check.picture(a, "flowchart TD; A --> B --> C; A -->|123456789012345678901234 details| C; Z", .{ .columns = 40 });
    defer art.release();
    try t.expectEqual(1, count(art, "123456789012345678901234"));
    try t.expectEqual(1, count(art, "details"));
    try t.expectEqual(3, count(art, "▼"));
    try t.expectEqual(0, count(art, "╪"));
    try verifyDagEdgeDrawn(a, art, 'A', 'B');
    try verifyDagEdgeDrawn(a, art, 'A', 'C');
    try verifyDagEdgeDrawn(a, art, 'B', 'C');
}

test "a horizontal bypass uses the span of the whole run for one caption" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    inline for (.{ "LR", "RL" }, .{ "▶", "◄" }) |dir, tip| {
        const chain = "flowchart " ++ dir ++ "; A --> B --> C --> D --> E; A -->";
        const plain = try check.picture(a, chain ++ " E", .{});
        defer plain.release();
        const labeled = try check.picture(a, chain ++ "|project dir| E", .{ .columns = plain.width });
        defer labeled.release();
        try t.expectEqual(5, count(labeled, tip));
        try t.expectEqual(1, count(labeled, "project dir"));
        try t.expectEqual(0, count(labeled, "→"));
        // Declaring the bypass before the final local edge must not
        // exchange the incoming ports or put the caption in a legend.
        const short = try check.picture(a, "flowchart " ++ dir ++ "; A --> B; A -->|project dir| C; B --> C", .{ .columns = 36 });
        defer short.release();
        try t.expectEqual(3, count(short, tip));
        try t.expectEqual(1, count(short, "project dir"));
        try t.expectEqual(0, count(short, "╪"));
        try t.expectEqual(0, count(short, "→"));
        const long = try check.picture(a, "flowchart " ++ dir ++ "; A --> B --> C --> D --> E --> F --> G; A -->|configuration directory path| G", .{ .columns = 70 });
        defer long.release();
        try t.expectEqual(1, count(long, "configuration directory path"));
        try t.expectEqual(0, count(long, "→"));

        const pair = try check.picture(a, "flowchart " ++ dir ++ "; A --> B --> C --> D; A -->|first| C; B -->|second| D", .{ .columns = 40 });
        defer pair.release();
        try t.expectEqual(5, count(pair, tip));
        try t.expectEqual(1, count(pair, "first"));
        try t.expectEqual(1, count(pair, "second"));
        try t.expectEqual(0, count(pair, "╪"));
        try t.expectEqual(0, count(pair, "→"));
    }
}

test "an enclosing subgraph preserves the drawing of an independent branch" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const body = "A --> B --> C --> D; A -->|PROJECT_ROOT 指向当前项目根目录| C";
    const plain = try check.picture(a, "flowchart TD; " ++ body, .{});
    defer plain.release();
    const framed = try check.picture(a, "flowchart TD; subgraph Box; " ++ body ++ "; end", .{ .columns = plain.width + 2 });
    defer framed.release();
    try t.expectEqual(plain.lines.len + 2, framed.lines.len);
    try t.expectEqual(1, count(framed, "Box"));
    for (plain.lines, framed.lines[1 .. framed.lines.len - 1]) |row, enclosed| {
        try t.expect(std.mem.startsWith(u8, enclosed, "│") and std.mem.endsWith(u8, enclosed, "│"));
        try t.expectEqualStrings(row, std.mem.trimEnd(u8, enclosed["│".len .. enclosed.len - "│".len], " "));
    }
}

test "overlapping bypasses leave separate forward paths for parallel short branches" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const body = "flowchart TD; A --> B; B --> C; B --> D --> E --> F --> G; C & G --> I; A -->|root| E; ";
    inline for (.{ "B --> H --> I", "B -->|extra| F" }) |extra| {
        const art = try check.picture(a, body ++ extra, .{ .columns = 40 });
        defer art.release();
        try t.expectEqual(0, count(art, "╪"));
        try t.expectEqual(1, count(art, "root"));
        try verifyDagEdgeDrawn(a, art, 'B', 'C');
        try verifyDagEdgeDrawn(a, art, 'A', 'E');
        const parallel = std.mem.endsWith(u8, extra, "I");
        try verifyDagEdgeDrawn(a, art, 'B', if (parallel) 'H' else 'F');
        if (!parallel) try t.expectEqual(1, count(art, "extra"));
        const row = for (art.lines) |line| {
            if (std.mem.indexOf(u8, line, " C ") != null) break line;
        } else return error.MissingBranch;
        try t.expect(std.mem.indexOf(u8, row, " G ") != null);
        if (parallel) try t.expect(std.mem.indexOf(u8, row, " H ") != null);
    }
}

test "labeled shortcuts merge at one arrow without looping over the sources" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const source =
        \\flowchart TD
        \\grok[Grok CLI] -->|最初移植到 TypeScript| lovely[lovely-mermaid]
        \\grok -.->|设计参考| meruni[Meruni]
        \\lovely -.->|布局参考与离线对照| meruni
        \\codex[Codex CLI] -.->|设计参考| meruni
    ;
    for ([_]usize{ 80, 40 }) |cols| {
        const art = try check.picture(arena.allocator(), source, .{ .columns = cols });
        defer art.release();
        try t.expect(art.width <= cols);
        try t.expectEqual(2, count(art, "▼")); // One at lovely-mermaid and one at Meruni.
        try t.expectEqual(1, count(art, "┼"));
        for (art.rows[0].spans) |span| try t.expect(!std.mem.eql(u8, @tagName(span.role), "edge"));
        try t.expectEqual(0, count(art, "╪"));
        try t.expectEqual(1, count(art, "最初移植到 TypeScript"));
        try t.expectEqual(2, count(art, "设计参考"));
        try t.expectEqual(1, count(art, "布局参考与离线对照"));
        // A legend would repeat the target instead of labeling the wire.
        for ([_]Str{ "lovely-mermaid", "Meruni" }) |target| try t.expectEqual(1, count(art, target));
    }
}

test "a shared arrow keeps all shortcut sources connected and rejects incompatible branches" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const prefix = "flowchart TD; A --> B; A --> D; B --> D; ";
    const shared = try check.picture(a, prefix ++ "C --> D", .{});
    defer shared.release();
    try t.expectEqual(2, count(shared, "▼"));
    for ("ABC") |from| try verifyDagEdgeDrawn(a, shared, from, 'D');
    try verifyDagEdgeDrawn(a, shared, 'A', 'B');
    try t.expectError(error.DroppedEdge, verifyDagEdgeDrawn(a, shared, 'C', 'B'));

    for ([_]Str{ "C -.-> D", "C <--> D", "C --> D; linkStyle 2 stroke:red" }) |last| {
        const separate = try check.picture(a, try std.mem.concat(a, u8, &.{ prefix, last }), .{});
        defer separate.release();
        try t.expectEqual(4, count(separate, "▼"));
    }
}

test "return wires preserve through traffic and both labels" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const art = try check.picture(a, "flowchart TD; A --> B & C & D; C --> A", .{});
    defer art.release();
    for ("BCD") |ch| try verifyDagEdgeDrawn(a, art, 'A', ch);
    const labels = try check.picture(a, "flowchart LR; A --> B --> C --> D; C -->|返回| A; D -->|retry| B", .{});
    defer labels.release();
    for ([_]Str{ "返回", "retry" }) |label| try t.expectEqual(1, count(labels, label));
}

test "mixed return markers stay on their own branches" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]Str{ "A <--> B; A --> C", "A --> B; A <--> C" }, "BC") |body, target| {
        const art = try check.picture(a, try std.mem.concat(a, u8, &.{ "flowchart LR; ", body }), .{});
        defer art.release();
        const cells = try gridCells(a, art);
        try t.expectEqual(1, count(art, "◄"));
        for (cells, 0..) |row, y| for (row, 0..) |glyph, x| {
            if (glyph == '◄') try t.expectEqual(@as(u21, target), try trace(cells, x, y));
        };
    }
}

fn gridCells(a: std.mem.Allocator, art: check.Picture) !Cells {
    const cells = try a.alloc([]const u21, art.lines.len);
    for (cells, art.lines) |*row, line| {
        const values = try a.alloc(u21, art.width);
        var it = (try std.unicode.Utf8View.init(line)).iterator();
        for (values) |*value| value.* = it.nextCodepoint() orelse ' ';
        row.* = values;
    }
    return cells;
}

// Reflect/transpose the *finished* diagram, not the router coordinates.
// This lets the same independent straight-through tracer check all four axes.
fn leftToRight(a: std.mem.Allocator, art: check.Picture, dir: Str) !Cells {
    const cells = try gridCells(a, art);
    const vertical = dir[0] == 'T' or dir[0] == 'B';
    const reverse = dir[0] == 'R' or dir[0] == 'B';
    const h = if (vertical) art.width else art.lines.len;
    const w = if (vertical) art.lines.len else art.width;
    const rows = try a.alloc([]const u21, h);
    for (rows, 0..) |*row, y| {
        const values = try a.alloc(u21, w);
        for (values, 0..) |*v, i| {
            const x = if (reverse) w - i - 1 else i;
            const original = if (vertical) cells[x][y] else cells[y][x];
            const rotated = if (vertical) switch (original) {
                '┐' => '└',
                '└' => '┐',
                '│' => '─',
                '─' => '│',
                '┬' => '├',
                '┴' => '┤',
                '▼' => '▶',
                '▲' => '◄',
                else => original,
            } else original;
            v.* = if (reverse) switch (rotated) {
                '┐' => '┌',
                '┌' => '┐',
                '└' => '┘',
                '┘' => '└',
                '┤' => '├',
                '├' => '┤',
                '◄' => '▶',
                '▶' => '◄',
                else => rotated,
            } else rotated;
        }
        row.* = values;
    }
    return rows;
}

fn verifyProduct(a: std.mem.Allocator, art: check.Picture, dir: Str, n: usize) !void {
    const cells = try leftToRight(a, art, dir);
    var pairs: [12][12]u8 = @splat(@splat(0));
    var heads: usize = 0;
    for (cells, 0..) |row, y| for (row, 0..) |glyph, x| {
        if (glyph == '▶') heads += 1;
        if (glyph != '├') continue;
        const from = try port(cells, x, y, false);
        const to = try trace(cells, x, y);
        try t.expect(from >= 'A' and from < 'A' + n and to > 'Z' - n and to <= 'Z');
        pairs[from - 'A']['Z' - to] += 1;
    };
    try t.expectEqual(n * n, heads);
    for (pairs[0..n]) |row| for (row[0..n]) |num| try t.expectEqual(1, num);
}

test "complete products: trace 2544 independent endpoint pairs in all directions" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    for ([_]Str{ "LR", "RL", "TD", "BT" }) |dir| {
        for (4..13) |n| {
            _ = arena.reset(.free_all);
            const a = arena.allocator();
            const lhs = "A&B&C&D&E&F&G&H&I&J&K&L";
            const rhs = "O&P&Q&R&S&T&U&V&W&X&Y&Z";
            const source = try std.fmt.allocPrint(a, "flowchart {s}; {s} --> {s}", .{ dir, lhs[0 .. 2 * n - 1], rhs[2 * (12 - n) ..] });
            const art = try check.picture(a, source, .{});
            defer art.release();
            if (n == 8) try t.expect(count(art, "╪") <= 784);
            try verifyProduct(a, art, dir, n);
        }
    }
}

test "independent mixed-axis chains cross only their own pair of gates" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const src = "flowchart LR; subgraph Input;direction TD; A-->X; C-->Y; E-->Z; end; subgraph Output;direction BT; B-->D; F-->G; H-->I; end; X-->H; Y-->B; Z-->F";
    const art = try check.picture(a, src, .{ .columns = 40 });
    defer art.release();
    const cells = try gridCells(a, art);
    try t.expectEqual(6, count(art, "╪"));
    try t.expectEqual(3, count(art, "▼"));
    try t.expectEqual(3, count(art, "▲"));
    try t.expectEqual(3, count(art, "▶"));
    for (cells, 0..) |row, y| for (row, 0..) |glyph, x| {
        if (glyph != '├') continue;
        const from = try port(cells, x, y, false);
        const expected: u21 = switch (from) {
            'X' => 'H',
            'Y' => 'B',
            'Z' => 'F',
            else => return error.WrongSource,
        };
        try t.expectEqual(expected, try trace(cells, x, y));
    };
}

test "packed tracks and scoped gates preserve every pair under a column budget" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const link = "A & B & C & D & E & F & G & H --> S & T & U & V & W & X & Y & Z";
    const groups = "subgraph Send; A & B & C & D & E & F & G & H; end; subgraph Receive; S & T & U & V & W & X & Y & Z; end; ";
    const four = try check.picture(a, @embedFile("../fixtures/flow-multi-4x4.mmd"), .{});
    defer four.release();
    try t.expect(four.width <= 33);
    try verifyProduct(a, four, "LR", 4);
    for ([_]Str{ "LR", "RL", "TD", "BT" }) |dir| {
        const hor = dir[0] == 'L' or dir[0] == 'R';
        const scoped = try std.mem.concat(a, u8, &.{ "flowchart ", dir, "; ", groups, link });
        const art = try check.picture(a, scoped, .{ .columns = if (hor) 80 else null, .limits = .{ .max_search_steps = 0 } });
        defer art.release();
        for ([_]Str{ "Send", "Receive" }) |group| try t.expectEqual(1, count(art, group));
        try verifyProduct(a, art, dir, 8);
        if (!hor) continue;
        const plain = try std.mem.concat(a, u8, &.{ "flowchart ", dir, "; ", link });
        for ([_]usize{ 80, 45 }) |cols| {
            const r = try check.picture(a, plain, .{ .columns = cols });
            defer r.release();
            try t.expect(r.width <= cols);
            if (cols == 80) try t.expect(count(r, "╪") <= 784);
            try verifyProduct(a, r, dir, 8);
        }
    }
}
