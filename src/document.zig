//! Parsing produces no cells. Each layout has independent placement and routing state.
const std = @import("std");
const c = @import("common.zig");
const Str = c.Str;
const Grid = c.Grid;
const Ctx = c.Ctx;
const width = c.width;
const trim = c.trim;
const eq = c.eq;
const starts = c.starts;
const bad = c.bad;
const flow = @import("flow.zig");
const Scope = @import("route.zig").Scope;
const scope_state = @import("state.zig");
const charts = @import("charts.zig");
const relations = @import("relations.zig");
const sequence = @import("sequence.zig");
const git = @import("gitgraph.zig");
const gantt = @import("gantt.zig");
const xy = @import("xychart.zig");

// Physical lines may span a quoted Markdown label. Store its explicit line
// breaks in the same form as a literal backslash-n in a node label.
fn split(ctx: *c.Parser, s: Str) ![]const Str {
    const a = ctx.a;
    var result: c.List(Str) = .empty;
    var lines = std.mem.splitScalar(u8, s, '\n');
    var continued = Continuation{};
    var indent = false;
    var quoted = false;
    var markdown = false;
    var acc_start: ?usize = null;
    var acc_buf: c.List(u8) = .empty;
    while (lines.next()) |raw| {
        try ctx.check();
        const line = std.mem.trimEnd(u8, raw, " \t\r");
        if (c.any(line, "\r") != null) return error.UnsupportedWidth;
        if (acc_start) |start_byte| {
            const t = trim(line);
            if (c.find(t, "}")) |close_i| {
                const before = trim(t[0..close_i]);
                if (trim(t[close_i + 1 ..]).len != 0) return bad;
                if (before.len != 0) {
                    if (acc_buf.items.len != 0) try acc_buf.append(a, ' ');
                    try acc_buf.appendSlice(a, before);
                }
                if (acc_buf.items.len == 0) return bad;
                const normalized = try c.fmt(a, "accDescr: {s}", .{acc_buf.items});
                const span = ctx.index.range(t) orelse return bad;
                try result.append(a, try ctx.index.rewrite(normalized, .{ .start = start_byte, .end = span.end }));
                acc_buf.clearRetainingCapacity();
                acc_start = null;
                continue;
            }
            if (t.len != 0) {
                if (acc_buf.items.len != 0) try acc_buf.append(a, ' ');
                try acc_buf.appendSlice(a, t);
            }
            continue;
        }
        var start: usize = if (quoted) line.len - std.mem.trimStart(u8, line, " \t").len else 0;
        var end = line.len;
        var entity_end: ?usize = null;
        var escaped = false;
        for (line, 0..) |b, i| {
            if (i & 4095 == 4095) try ctx.check();
            if (escaped) {
                escaped = false;
                continue;
            }
            if (quoted and b == '\\') {
                escaped = true;
                continue;
            }
            if (b == '"') {
                quoted = !quoted;
                markdown = quoted and starts(line[i + 1 ..], "`");
            }
            if (quoted) continue;
            if (b == '%' and starts(line[i..], "%%")) {
                end = i;
                break;
            }
            // Only a recognized reference owns its terminator: in A&B;C,
            // the semicolon still separates statements.
            if (b == '&' or (b == '#' and result.items.len != 0 and c.ieq(result.items[0], "sequenceDiagram"))) {
                if (c.find(line[i..@min(line.len, i + 12)], ";")) |n| {
                    const from = i + @as(usize, @intFromBool(b == '&'));
                    if (c.entity(line[from .. i + n]) != null) entity_end = i + n;
                }
            }
            if (b == ';' and !indent and i != entity_end) {
                const st = try continued.statement(ctx, line[start..i], false);
                if (st.len != 0) try result.append(a, st);
                start = i + 1;
            }
        }
        if (quoted) {
            if (!markdown) return bad;
            try continued.add(ctx, line[start..end]);
            try continued.text.appendSlice(a, "\\n");
            continue;
        }
        const last = try continued.statement(ctx, line[start..end], indent);
        const trimmed_last = trim(last);
        if (trimmed_last.len != 0) {
            if (!indent and starts(trimmed_last, "accDescr") and trimmed_last.len > 8 and (trimmed_last[8] == '{' or std.ascii.isWhitespace(trimmed_last[8]))) {
                const after_kw = trim(trimmed_last[8..]);
                if (starts(after_kw, "{")) {
                    const original = ctx.index.range(trimmed_last) orelse return bad;
                    const body = after_kw[1..];
                    if (c.find(body, "}")) |close_i| {
                        const inner = trim(body[0..close_i]);
                        if (inner.len == 0 or trim(body[close_i + 1 ..]).len != 0) return bad;
                        try result.append(a, try ctx.index.rewrite(try c.fmt(a, "accDescr: {s}", .{inner}), original));
                    } else {
                        acc_start = original.start;
                        acc_buf.clearRetainingCapacity();
                        const inner = trim(body);
                        if (inner.len != 0) try acc_buf.appendSlice(a, inner);
                    }
                    continue;
                }
            }
            try result.append(a, last);
            if (result.items.len == 1 and c.ieq(last, "mindmap")) indent = true;
        }
    }
    if (quoted or acc_start != null) return bad;
    return result.items;
}

const Continuation = struct {
    text: c.List(u8) = .empty,
    pieces: c.List(struct { input: Str, at: usize }) = .empty,

    fn add(self: *Continuation, ctx: *c.Parser, part: Str) !void {
        if (part.len == 0) return;
        try self.pieces.append(ctx.a, .{ .input = part, .at = self.text.items.len });
        try self.text.appendSlice(ctx.a, part);
    }

    fn statement(self: *Continuation, ctx: *c.Parser, line: Str, indent: bool) !Str {
        if (self.text.items.len == 0) return if (indent) line else trim(line);
        try self.add(ctx, line);
        const text = try self.text.toOwnedSlice(ctx.a);
        for (self.pieces.items) |piece| {
            try ctx.index.fragments.append(ctx.a, .{
                .text = text[piece.at..][0..piece.input.len],
                .start = @intFromPtr(piece.input.ptr) - @intFromPtr(ctx.index.source.ptr),
            });
        }
        self.pieces.clearRetainingCapacity();
        return if (indent) text else trim(text);
    }
};

const Body = union(enum) {
    flowchart: []const Scope,
    state: []const Scope,
    relations: relations.Model,
    sequence: sequence.Model,
    git: git.Model,
    pie: charts.Pie,
    timeline: charts.Timeline,
    mindmap: charts.Mindmap,
    gantt: gantt.Model,
    xy: xy.Model,

    fn parse(ctx: *c.Parser, head: Str, body: []const Str) c.Err!Body {
        const name, const tail = c.word(head);

        if (c.oneOf(name, "graph flowchart")) return .{ .flowchart = try flow.parse(ctx, body, try @import("route.zig").Dir.parse(tail)) };
        if (c.ieq(name, "pie")) return .{ .pie = try charts.parsePie(ctx, body, tail) };
        if (c.oneOf(name, "gitgraph gitgraph:")) return .{ .git = try git.parse(ctx, body, tail) };
        if (c.ieq(name, "timeline") and (tail.len == 0 or c.oneOf(tail, "TD TB"))) return .{ .timeline = try charts.parseTimeline(ctx, body) };
        if (tail.len != 0) return bad;
        if (c.ieq(name, "sequenceDiagram")) return .{ .sequence = try sequence.parse(ctx, body) };
        if (c.oneOf(name, "classDiagram classDiagram-v2 erDiagram")) return .{ .relations = try relations.parse(ctx, body, c.ieq(name, "erDiagram")) };
        if (c.oneOf(name, "stateDiagram stateDiagram-v2")) return .{ .state = try scope_state.parse(ctx, body) };
        if (c.ieq(name, "mindmap")) return .{ .mindmap = try charts.parseMindmap(ctx, body) };
        if (c.ieq(name, "gantt")) return .{ .gantt = try gantt.parse(ctx, body) };
        if (c.oneOf(name, "xychart xychart-beta")) return .{ .xy = try xy.parse(ctx, body) };
        ctx.problem = .unsupported;
        return bad;
    }

    fn layout(body: *const Body, ctx: *Ctx) c.Err!Grid {
        return switch (body.*) {
            .flowchart => |model| flow.layout(ctx, model),
            .state => |model| scope_state.arrange(ctx, model),
            .relations => |model| relations.layout(ctx, model),
            .sequence => |model| sequence.layout(ctx, model),
            .git => |model| git.layout(ctx, model),
            .pie => |model| charts.pie(ctx, model),
            .timeline => |model| charts.timeline(ctx, model),
            .mindmap => |model| charts.mindmap(ctx, model),
            .gantt => |model| gantt.layout(ctx, model),
            .xy => |model| xy.layout(ctx, model),
        };
    }
};

body: Body,
elements: []const c.source_map.Element,
headings: [3]Str,
heading_ids: [3]c.Id,
styles: []const c.Style,
defs: c.Defs,
notices: []const c.Notice,

fn sourceOrder(_: void, lhs: c.Notice, rhs: c.Notice) bool {
    const a = lhs.range orelse return false;
    const b = rhs.range orelse return true;
    return a.start < b.start;
}

pub fn parse(ctx: *c.Parser) c.Err!@This() {
    const a = ctx.a;
    const source = ctx.index.source;

    try @import("width.zig").validate(source);
    var src = trim(source);
    if (starts(src, "\xef\xbb\xbf")) src = trim(src[3..]);
    var title: Str = "";
    if (starts(src, "---\n") or starts(src, "---\r\n")) {
        var lines = std.mem.splitScalar(u8, src, '\n');
        _ = lines.next();
        while (lines.next()) |raw_line| {
            const line = std.mem.trimEnd(u8, raw_line, " \t\r");
            if (c.any(line, "\r") != null) return error.UnsupportedWidth;
            if (eq(trim(line), "---")) {
                src = lines.rest();
                break;
            }
            if (title.len == 0 and starts(line, "title:")) {
                const raw_title = trim(line[6..]);
                if (raw_title.len != 0) {
                    title = try c.label(a, raw_title);
                    ctx.heading_ids[0] = try ctx.index.add(.heading, "title", raw_title);
                }
            }
            const trimmed_line = trim(line);
            if (starts(trimmed_line, "mainBranchName:")) {
                const value = try c.label(a, trimmed_line["mainBranchName:".len..]);
                if (value.len == 0) return bad;
                ctx.main_branch = value;
            }
        } else return bad;
    }
    const parts = try split(ctx, src);
    if (parts.len < 2) return bad;
    try ctx.locate(parts[0]);
    const body = try Body.parse(ctx, parts[0], parts[1..]);
    // Limits on local symbol tables are not sufficient for disjoint scopes.
    if ((body == .flowchart or body == .state) and ctx.index.entries.items.len > ctx.limits.max_nodes) {
        var count: usize = 0;
        for (ctx.index.entries.items) |entry| if (entry.kind == .node) {
            if (count == ctx.limits.max_nodes) return error.LimitNodes;
            count += 1;
        };
    }
    // Resolve named selectors here. Visibility is a separate per-layout
    // question: an explicitly collapsed member still exists in the source.
    for (ctx.styles.items) |style| {
        if (style.id.len == 0) continue;
        var bound = false;
        for (ctx.index.entries.items) |entry| {
            if (entry.kind != .node and entry.kind != .group and entry.kind != .relationship) continue;
            const key = if (eq(entry.key, "@start")) @as(Str, "start") else if (eq(entry.key, "@end")) "end" else entry.key;
            if (!eq(style.id, key)) continue;
            bound = true;
            for (ctx.selectors.items) |selector| {
                if (eq(selector, key)) try ctx.index.reference(entry.id, selector);
            }
        }
        if (!bound) return ctx.unresolved(style.id);
    }
    if (ctx.notices.items.len > 1) std.mem.sort(c.Notice, ctx.notices.items, {}, sourceOrder);
    return .{
        .body = body,
        .elements = try ctx.index.finish(),
        .heading_ids = ctx.heading_ids,
        .headings = .{ title, ctx.access_title, ctx.access_description },
        .styles = ctx.styles.items,
        .defs = ctx.defs,
        .notices = ctx.notices.items,
    };
}

pub fn layout(doc: *const @This(), ctx: *Ctx) c.Err!Grid {
    ctx.styles = doc.styles;
    const headings = doc.headings;
    var n: usize = 0;
    var title_width: usize = 0;
    for (headings) |heading| if (heading.len != 0) {
        title_width = @max(title_width, width(heading));
        n += 1;
    };
    const extra = if (n == 0) 0 else n + 1;
    if (title_width > ctx.cols or ctx.cols == 0) return error.TooWide;
    if (ctx.rows <= extra) return ctx.heightExceeded();
    try ctx.work.candidate();
    var body_ctx = ctx.*;
    body_ctx.rows -= extra;
    var art = try doc.body.layout(&body_ctx);
    if (n != 0) {
        const w = @max(art.w, title_width);
        var page = try Grid.init(ctx, w, art.h + n + 1);
        var y: usize = 0;
        for (headings, doc.heading_ids) |heading, id| if (heading.len != 0) {
            page.owner = id;
            page.write((w - width(heading)) / 2, y, heading, .title);
            y += 1;
        };
        page.blit(0, n + 1, art);
        art = page;
    }
    try art.validate(ctx);
    return art;
}
