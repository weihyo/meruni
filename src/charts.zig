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

const Slice = struct { element: c.Id, name: Str, val: f64, suffix: Str = "" };
pub const Pie = struct { title: c.Heading, slices: []const Slice, sum: f64, max_data: usize };

pub fn parsePie(ctx: *c.Parser, lines: []const Str, opts: Str) c.Err!Pie {
    const a = ctx.a;
    const first, const rest = c.word(opts);
    const show = c.ieq(first, "showData");
    const hdr, const initial = c.word(if (show) rest else opts);
    if (hdr.len != 0 and (!c.ieq(hdr, "title") or initial.len == 0)) return bad;
    var title = c.Heading{};
    if (initial.len != 0) try title.set(ctx, initial);

    var slices: c.List(Slice) = .empty;
    var sum: f64 = 0;

    var max_data: usize = 0;
    for (lines) |line| {
        try ctx.locate(line);
        const k, const t = c.word(line);
        if (c.ieq(k, "title") and !starts(t, ":")) {
            if (t.len == 0) return bad;
            try title.set(ctx, t);
            continue;
        }
        const split = std.mem.findScalarLast(u8, line, ':') orelse return bad;
        const name = try c.label(a, line[0..split]);
        const val = std.fmt.parseFloat(f64, trim(line[split + 1 ..])) catch return bad;
        if (!std.math.isFinite(val) or val < 0 or name.len == 0) return bad;
        if (slices.items.len >= ctx.limits.max_pie_slices) return error.LimitPieSlices;
        try slices.append(a, .{ .element = try ctx.index.add(.slice, name, line), .name = name, .val = if (val == 0) 0 else val });
        sum += val;
    }
    if (slices.items.len == 0 or !std.math.isFinite(sum)) return bad;
    for (slices.items) |*item| {
        const pct: usize = if (sum == 0) 0 else @intFromFloat(@round(item.val / sum * 100));
        item.suffix = if (show) try c.fmt(a, "{d:>3}%  ({d})", .{ pct, item.val }) else try c.fmt(a, "{d:>3}%", .{pct});
        max_data = @max(max_data, item.suffix.len);
    }
    return .{ .title = title, .slices = slices.items, .sum = sum, .max_data = max_data };
}

pub fn pie(ctx: *Ctx, model: Pie) c.Err!Grid {
    const a = ctx.a;
    const title = model.title.text;
    const sum = model.sum;
    const max_data = model.max_data;
    const wrapped = try a.alloc([]const Str, model.slices.len);
    var max_name: usize = 0;
    // Reserve a readable bar and a numeric column. Long labels flow into
    // continuation rows; neither the name nor its value may be shortened.
    const budget = @min(32, ctx.cols -| (max_data + 7));
    if (budget == 0) return error.TooWide;
    var height: usize = 0;
    for (model.slices, wrapped) |item, *parts| {
        parts.* = try c.wrapLines(a, item.name, budget);
        max_name = @max(max_name, c.measureLines(parts.*)[0]);
        height += parts.*.len;
    }
    const x = max_name + 2;
    const fixed = x + 1 + max_data;
    const len = std.math.clamp(ctx.cols -| fixed, 4, 20);
    const w = fixed + len;
    const headings: []const Str = if (title.len > 0) try c.wrapLines(a, title, w) else &.{};
    var g = try Grid.init(ctx, w, height + headings.len);
    g.owner = model.title.element;
    for (headings, 0..) |heading, row| g.write((w - width(heading)) / 2, row, heading, .title);
    var y = headings.len;
    for (model.slices, wrapped) |item, parts| {
        g.owner = item.element;
        const units: usize = if (item.val > 0) @max(1, @as(usize, @intFromFloat(@round(item.val / sum * @as(f64, @floatFromInt(len * 8)))))) else 0;
        for (parts, 0..) |line, j| g.write(0, y + j, line, .text);
        g.line(x, x + units / 8, y, "█", .edge);
        if (units % 8 > 0) g.put(x + units / 8, y, ([_]Str{ "", "▏", "▎", "▍", "▌", "▋", "▊", "▉" })[units % 8], .edge);
        g.line(x + (units + 7) / 8, x + len, y, "░", .border);
        g.write(x + len + 1, y, item.suffix, .edgeLabel);
        y += parts.len;
    }
    return g;
}
fn timelinePart(rest: *?Str) ?Str {
    const s = rest.* orelse return null;
    if (c.outside(s, ":")) |i| {
        rest.* = s[i + 1 ..];
        return trim(s[0..i]);
    }
    rest.* = null;
    return trim(s);
}

const TimelineEntry = union(enum) {
    section: struct { element: c.Id, title: Str },
    period: struct { element: c.Id, key: Str, events: []const Str },
};

fn minWordCap(text: Str) usize {
    var min_w: usize = 0;
    var rest = text;
    while (true) {
        const split = c.find(rest, "\\n");
        const seg = trim(rest[0 .. split orelse rest.len]);
        var words = std.mem.tokenizeScalar(u8, seg, ' ');
        while (words.next()) |word| {
            const ww = width(word);
            if (ww <= 28) min_w = @max(min_w, ww);
        }
        if (split) |i| {
            rest = rest[i + 2 ..];
        } else break;
    }
    return min_w;
}

fn buildTimeline(ctx: *Ctx, heading: c.Heading, entries: []const TimelineEntry, section_cap: usize, period_cap: usize, event_cap: usize) c.Err!Grid {
    const a = ctx.a;
    const title = heading.text;
    const Row = struct { element: c.Id, section: bool = false, continuation: bool = false, key: Str, value: Str = "" };
    var rows: c.List(Row) = .empty;
    var pw: usize = 0;
    for (entries) |entry| {
        switch (entry) {
            .section => |sec| {
                for (try c.wrapLines(a, sec.title, section_cap)) |line| try rows.append(a, .{ .element = sec.element, .section = true, .key = line });
            },
            .period => |item| {
                const keys = if (item.key.len > 0) try c.wrapLines(a, item.key, period_cap) else &[_]Str{""};
                pw = @max(pw, c.measureLines(keys)[0]);
                for (keys[0 .. keys.len - 1]) |part| try rows.append(a, .{ .element = item.element, .key = part });
                var key = keys[keys.len - 1];
                for (item.events) |ev| {
                    for (try c.wrapLines(a, ev, event_cap), 0..) |part, i| {
                        try rows.append(a, .{ .element = item.element, .key = key, .value = part, .continuation = i != 0 });
                        key = "";
                    }
                }
                if (key.len != 0) try rows.append(a, .{ .element = item.element, .key = key });
            },
        }
        if (rows.items.len > ctx.limits.max_timeline_rows) return error.LimitTimelineRows;
    }
    if (rows.items.len == 0) return bad;
    var title_lines: []const Str = &.{};
    var tw: usize = 0;
    if (title.len > 0) {
        if (width(title) + 6 <= ctx.cols) {
            const one = try a.alloc(Str, 1);
            one[0] = title;
            title_lines = one;
            tw = width(title) + 6;
        } else {
            const title_min = minWordCap(title);
            if (ctx.cols < 6 + @max(@as(usize, 1), title_min)) return error.TooWide;
            title_lines = try c.wrapLines(a, title, ctx.cols - 6);
            tw = c.measureLines(title_lines)[0] + 6;
        }
    }
    var w = tw;
    for (rows.items) |r| w = @max(w, if (r.section) width(r.key) else if (r.value.len > 0) pw + 3 + width(r.value) else @max(pw + 3, width(r.key)));
    const off = title_lines.len;
    var g = try Grid.init(ctx, w, rows.items.len + off);
    g.owner = heading.element;
    for (title_lines, 0..) |tl, row| {
        if (row == 0) {
            const line_w = width(tl) + 6;
            const x = (w - line_w) / 2;
            g.write(x, row, "──", .edge);
            g.write(x + 2, row, try c.fmt(a, " {s} ", .{tl}), .title);
            g.write(x + line_w - 2, row, "──", .edge);
        } else {
            g.write((w - width(tl)) / 2, row, tl, .title);
        }
    }
    for (rows.items, off..) |r, y| {
        g.owner = r.element;
        g.write(0, y, r.key, if (r.section) .title else .text);
        if (r.value.len > 0) {
            if (!r.continuation) g.put(pw + 1, y, "─", .edge);
            g.write(pw + 3, y, r.value, .edgeLabel);
        }
    }
    return g;
}

pub const Timeline = struct {
    title: c.Heading,
    entries: []const TimelineEntry,
    has_events: bool,
    natural_pw: usize,
    min_sec: usize,
    min_period: usize,
    min_event: usize,
};

pub fn parseTimeline(ctx: *c.Parser, lines: []const Str) c.Err!Timeline {
    const a = ctx.a;
    var entries: c.List(TimelineEntry) = .empty;
    var title = c.Heading{};
    var period = false;
    var has_events = false;
    var natural_pw: usize = 0;
    var min_sec: usize = 0;
    var section: Str = "";
    var min_period: usize = 0;
    var min_event: usize = 0;
    for (lines) |s| {
        try ctx.locate(s);
        const kind, const t = c.word(s);
        if (c.oneOf(kind, "title section")) {
            if (t.len == 0) return bad;
            if (c.ieq(kind, "title")) {
                try title.set(ctx, t);
                continue;
            }
            const sec = try c.label(a, t);
            if (sec.len == 0) return bad;
            min_sec = @max(min_sec, minWordCap(sec));
            section = sec;
            try entries.append(a, .{ .section = .{ .element = try ctx.index.add(.group, sec, s), .title = sec } });
            period = false;
        } else {
            var rest: ?Str = s;
            const key = try c.label(a, timelinePart(&rest).?);
            if (key.len == 0 and !period) return bad;
            natural_pw = @max(natural_pw, @min(28, width(key)));
            min_period = @max(min_period, minWordCap(key));
            var evs: c.List(Str) = .empty;
            while (timelinePart(&rest)) |ev| {
                if (ev.len == 0) return bad;
                const clean = try c.label(a, ev);
                if (clean.len == 0) return bad;
                min_event = @max(min_event, minWordCap(clean));
                try evs.append(a, clean);
                has_events = true;
            }
            const element = try ctx.index.add(.period, key, s);
            ctx.index.entries.items[element.index()].scope = section;
            try entries.append(a, .{ .period = .{ .element = element, .key = key, .events = evs.items } });
            period = true;
        }
        if (entries.items.len > ctx.limits.max_timeline_rows) return error.LimitTimelineRows;
    }
    if (entries.items.len == 0) return bad;
    return .{
        .title = title,
        .entries = entries.items,
        .has_events = has_events,
        .natural_pw = natural_pw,
        .min_sec = min_sec,
        .min_period = min_period,
        .min_event = min_event,
    };
}

pub fn timeline(ctx: *Ctx, model: Timeline) c.Err!Grid {
    const title = model.title;
    const entries = model.entries;
    return buildTimeline(ctx, title, entries, 28, 28, 28) catch |err| {
        if (err != error.TooWide) return err;
        try ctx.work.candidate();
        const sec_cap = @min(28, ctx.cols);
        if (sec_cap == 0 or sec_cap < model.min_sec) return error.TooWide;
        if (!model.has_events) {
            if (sec_cap < model.min_period) return error.TooWide;
            return buildTimeline(ctx, title, entries, sec_cap, sec_cap, 28);
        }
        if (model.natural_pw + 3 < ctx.cols) {
            const ev_cap = @min(28, ctx.cols - model.natural_pw - 3);
            if (ev_cap >= model.min_event) {
                if (buildTimeline(ctx, title, entries, sec_cap, @min(28, model.natural_pw), ev_cap)) |art| {
                    return art;
                } else |narrow_err| if (narrow_err != error.TooWide) return narrow_err;
                try ctx.work.candidate();
            }
        }
        const p_floor = @max(@as(usize, 1), model.min_period);
        const e_floor = @max(@as(usize, 1), model.min_event);
        if (ctx.cols < p_floor + 3 + e_floor) return error.TooWide;
        const p_cap = @min(28, @max(p_floor, (ctx.cols - 3) / 3));
        if (ctx.cols < p_cap + 3 + e_floor) {
            return buildTimeline(ctx, title, entries, sec_cap, p_floor, @min(28, ctx.cols - 3 - p_floor));
        }
        return buildTimeline(ctx, title, entries, sec_cap, p_cap, @min(28, ctx.cols - 3 - p_cap));
    };
}
const TreeNode = struct { element: c.Id, depth: usize, name: Str, key: Str };
pub const Mindmap = []const TreeNode;

pub fn parseMindmap(ctx: *c.Parser, lines: []const Str) c.Err!Mindmap {
    var nodes: c.List(TreeNode) = .empty;
    const max_depth = @min(ctx.limits.max_mindmap_depth, lines.len);
    if (max_depth == 0) return error.LimitMindmapDepth;
    const indent = try ctx.a.alloc(usize, max_depth);
    var depth: usize = 0;

    for (lines) |line| {
        try ctx.locate(line);
        const s = trim(line);
        if (starts(s, "::icon(") and c.ends(s, ")")) {
            if (nodes.items.len == 0) return bad;
            try ctx.warnAt(s, .omitted_icon, "mindmap icon omitted in text output");
            continue;
        }
        if (starts(s, ":::")) {
            const node = nodes.getLastOrNull() orelse return bad;
            var classes = std.mem.tokenizeAny(u8, s[3..], " \t");
            while (classes.next()) |name| try ctx.classes(node.key, name);
            continue;
        }
        const n = line.len - std.mem.trimStart(u8, line, " \t").len;
        while (depth > 0 and indent[depth - 1] >= n) depth -= 1;
        if (depth >= max_depth) return error.LimitMindmapDepth;
        if (nodes.items.len >= ctx.limits.max_mindmap_nodes) return error.LimitMindmapNodes;
        indent[depth] = n;
        var raw = s;
        for ([_]Str{ "(((", "((", "))", "(-", "{{", "[", "(" }, [_]Str{ ")))", "))", "((", "-)", "}}", "]", ")" }) |l, r| {
            const i = c.find(s, l) orelse continue;
            if (i > 0 and !c.id(s[0..i])) continue;
            if (c.ends(s[i + l.len ..], r)) {
                raw = s[i + l.len .. s.len - r.len];
                break;
            }
        }
        const name = try c.label(ctx.a, raw);
        if (width(name) == 0) return bad;

        const key = try c.fmt(ctx.a, "item{d}", .{nodes.items.len});
        try nodes.append(ctx.a, .{ .element = try ctx.index.add(.node, key, line), .depth = depth, .name = name, .key = key });
        depth += 1;
    }
    if (nodes.items.len == 0) return bad;
    return nodes.items;
}

pub fn mindmap(ctx: *Ctx, nodes: Mindmap) c.Err!Grid {
    var w: usize = 0;
    var height: usize = 0;
    const wrapped = try ctx.a.alloc([]const Str, nodes.len);
    for (nodes, wrapped) |node, *parts| {
        const limit = @min(24, ctx.cols -| node.depth * 4);
        if (limit == 0) return error.TooWide;
        parts.* = try c.wrapLines(ctx.a, node.name, limit);
        height += parts.*.len;
        w = @max(w, node.depth * 4 + c.measureLines(parts.*)[0]);
    }
    var g = try Grid.init(ctx, w, height);
    const more = try ctx.a.alloc(bool, nodes.len);
    @memset(more, false);
    var row: usize = 0;
    for (nodes, 0..) |n, y| {
        g.owner = n.element;
        more[n.depth] = false;
        for (nodes[y + 1 ..]) |next| if (next.depth <= n.depth) {
            more[n.depth] = next.depth == n.depth;
            break;
        };
        for (wrapped[y], 0..) |part, j| {
            for (0..n.depth) |i| {
                const last = j == 0 and i + 1 == n.depth;
                const prefix: Str = if (more[i + 1]) (if (last) @as(Str, "├── ") else "│   ") else if (last) "└── " else "    ";
                g.write(i * 4, row, prefix, .edge);
            }
            g.write(n.depth * 4, row, part, .text);
            g.mark(ctx, n.key, n.depth * 4, row, width(part), 1);
            row += 1;
        }
    }
    return g;
}
