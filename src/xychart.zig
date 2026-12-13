const std = @import("std");
const c = @import("common.zig");
const Str = c.Str;
const Grid = c.Grid;
const Ctx = c.Ctx;
const width = c.width;
const trim = c.trim;
const starts = c.starts;
const bad = c.bad;

const Series = struct {
    element: c.Id,
    kind: enum { bar, line },
    values: []const f64,
};

fn parseBracketList(a: c.Alloc, raw: Str) ![]const Str {
    const s = trim(raw);
    if (s.len < 2 or s[0] != '[' or s[s.len - 1] != ']') return bad;
    const inner = trim(s[1 .. s.len - 1]);
    if (inner.len == 0) return bad;
    var items: c.List(Str) = .empty;
    var start: usize = 0;
    var quoted = false;
    for (inner, 0..) |ch, i| {
        if (ch == '"' and !c.escaped(inner, i)) quoted = !quoted;
        if (quoted) continue;
        if (ch == ',') {
            const part = trim(inner[start..i]);
            if (part.len == 0) return bad;
            try items.append(a, part);
            start = i + 1;
        }
    }
    if (quoted) return bad;
    const tail = trim(inner[start..]);
    if (tail.len == 0) return bad;
    try items.append(a, tail);
    return items.items;
}

fn parseRange(raw: Str) ?[2]f64 {
    const pair = c.cut(raw, "-->") orelse return null;
    const lo = std.fmt.parseFloat(f64, pair[0]) catch return null;
    const hi = std.fmt.parseFloat(f64, pair[1]) catch return null;
    if (!std.math.isFinite(lo) or !std.math.isFinite(hi) or hi <= lo or !std.math.isFinite(hi - lo)) return null;
    return .{ lo, hi };
}

fn formatTick(a: c.Alloc, v: f64) !Str {
    const rounded = @round(v);
    if (@abs(v - rounded) < 1e-6 and @abs(rounded) < 1e12) {
        const iv: i64 = @intFromFloat(rounded);
        return c.fmt(a, "{d}", .{iv});
    }
    return c.fmt(a, "{d:.1}", .{v});
}

fn parseAxis(a: c.Alloc, rest: Str, is_x: bool) !struct {
    label: Str = "",
    categories: []const Str = &.{},
    range: ?[2]f64 = null,
} {
    var s = trim(rest);
    if (s.len == 0) return bad;
    var label: Str = "";
    if (starts(s, "\"")) {
        const tok = try c.token(&s);
        label = try c.label(a, tok);
    } else if (!starts(s, "[") and parseRange(s) == null) {
        // Optional bare label before `[...]` or `min --> max`.
        if (c.find(s, "[")) |bi| {
            label = try c.label(a, trim(s[0..bi]));
            s = trim(s[bi..]);
        } else if (c.find(s, "-->")) |_| {
            const w1, const after = c.word(s);
            if (parseRange(after) != null) {
                label = try c.label(a, w1);
                s = after;
            }
        } else {
            label = try c.label(a, s);
            s = "";
        }
    }
    if (s.len == 0) {
        if (label.len == 0) return bad;
        return .{ .label = label };
    }
    if (starts(s, "[")) {
        if (!is_x) return bad;
        const raw_cats = try parseBracketList(a, s);
        const cats = try a.alloc(Str, raw_cats.len);
        for (raw_cats, cats) |rc, *dst| {
            dst.* = try c.label(a, rc);
            if (dst.len == 0) return bad;
        }
        return .{ .label = label, .categories = cats };
    }
    if (parseRange(s)) |rng| {
        return .{ .label = label, .range = rng };
    }
    return bad;
}

pub const Model = struct {
    title: c.Heading,
    axes: [2]c.Id,
    x_label: Str,
    y_label: Str,
    categories: []const Str,
    series: []const Series,
    y_min: f64,
    y_max: f64,
};

pub fn parse(ctx: *c.Parser, lines: []const Str) c.Err!Model {
    const a = ctx.a;
    var title = c.Heading{};
    var axes: [2]c.Id = @splat(.none);
    var x_label: Str = "";
    var y_label: Str = "";
    var categories: []const Str = &.{};
    var x_range: ?[2]f64 = null;
    var y_range: ?[2]f64 = null;
    var series: c.List(Series) = .empty;

    for (lines) |s| {
        try ctx.locate(s);
        if (starts(s, "accTitle:") or starts(s, "accDescr:")) {
            try ctx.accessHeading(s);
            continue;
        }
        const kind, const rest = c.word(s);
        if (c.oneOf(kind, "x-axis y-axis")) {
            const axis = &axes[@intFromBool(c.ieq(kind, "y-axis"))];
            if (axis.* == .none) {
                axis.* = try ctx.index.add(.axis, kind, s);
            } else try ctx.index.reference(axis.*, s);
        }
        if (c.ieq(kind, "title")) {
            if (rest.len == 0) return bad;
            try title.set(ctx, rest);
        } else if (c.ieq(kind, "x-axis")) {
            const ax = try parseAxis(a, rest, true);
            x_label = ax.label;
            categories = ax.categories;
            x_range = ax.range;
        } else if (c.ieq(kind, "y-axis")) {
            const ax = try parseAxis(a, rest, false);
            y_label = ax.label;
            y_range = ax.range;
        } else if (c.oneOf(kind, "bar line")) {
            const raw_vals = try parseBracketList(a, rest);
            if (raw_vals.len > ctx.limits.max_xy_points) return error.LimitXyPoints;
            const vals = try a.alloc(f64, raw_vals.len);
            for (raw_vals, vals) |rv, *dst| {
                const v = std.fmt.parseFloat(f64, rv) catch return bad;
                if (!std.math.isFinite(v)) return bad;
                dst.* = v;
            }
            if (series.items.len >= 8) return error.Series;
            try series.append(a, .{
                .element = try ctx.index.add(.series, kind, s),
                .kind = if (c.ieq(kind, "bar")) .bar else .line,
                .values = vals,
            });
        } else return bad;
    }
    if (series.items.len == 0) return bad;

    const n = series.items[0].values.len;
    if (n == 0) return bad;
    if (n > ctx.limits.max_xy_points) return error.LimitXyPoints;
    for (series.items) |ser| if (ser.values.len != n) return bad;
    if (categories.len > 0 and categories.len != n) return bad;

    // Synthesize category ticks if x-axis used a numeric range or was omitted.
    if (categories.len == 0) {
        const gen = try a.alloc(Str, n);
        for (0..n) |i| {
            if (x_range) |xr| {
                // Scale by a fraction, not the raw index: a valid finite
                // range can overflow when multiplied by the number of ticks.
                const value = if (i == 0) xr[0] else if (i == n - 1) xr[1] else blk: {
                    const fraction = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(n - 1));
                    break :blk xr[0] + (xr[1] - xr[0]) * fraction;
                };
                gen[i] = try formatTick(a, value);
            } else {
                gen[i] = try c.fmt(a, "{d}", .{i + 1});
            }
        }
        categories = gen;
    }

    var y_min: f64 = undefined;
    var y_max: f64 = undefined;
    if (y_range) |yr| {
        y_min = yr[0];
        y_max = yr[1];
    } else {
        y_min = series.items[0].values[0];
        y_max = series.items[0].values[0];
        for (series.items) |ser| for (ser.values) |v| {
            y_min = @min(y_min, v);
            y_max = @max(y_max, v);
        };
        if (y_min > 0) y_min = 0;
        if (y_max < 0) y_max = 0;
        if (y_max <= y_min) y_max = y_min + 1;
    }
    if (y_max <= y_min or !std.math.isFinite(y_max - y_min)) return bad;
    return .{
        .title = title,
        .axes = axes,
        .x_label = x_label,
        .y_label = y_label,
        .categories = categories,
        .series = series.items,
        .y_min = y_min,
        .y_max = y_max,
    };
}

pub fn layout(ctx: *Ctx, model: Model) c.Err!Grid {
    const a = ctx.a;
    const title = model.title.text;
    const x_label = model.x_label;
    const y_label = model.y_label;
    const categories = model.categories;
    const n = categories.len;
    const series = model.series;
    const y_min = model.y_min;
    const y_max = model.y_max;
    const y_mid = y_min / 2.0 + y_max / 2.0;

    const tick_top = try formatTick(a, y_max);
    const tick_mid = try formatTick(a, y_mid);
    const tick_bot = try formatTick(a, y_min);
    const y_axis_w = @max(width(tick_top), width(tick_mid), width(tick_bot));

    var bar_count: usize = 0;
    for (series) |ser| if (ser.kind == .bar) {
        bar_count += 1;
    };
    var max_cat_w: usize = 1;
    for (categories) |cat| max_cat_w = @max(max_cat_w, width(cat));
    const min_slot = @max(max_cat_w + 1, bar_count + 1);
    const ideal_slot = @max(min_slot, @as(usize, 4));
    const axis_x = y_axis_w + 1;
    const max_slot = if (ctx.cols > axis_x + 2) (ctx.cols - axis_x - 2) / n else 0;
    if (max_slot < min_slot) return error.TooWide;
    const slot_w = @min(ideal_slot, max_slot);
    const plot_w = n * slot_w + 1;
    var w = axis_x + 1 + plot_w;
    if (y_label.len > 0) w = @max(w, width(y_label));
    if (x_label.len > 0) w = @max(w, axis_x + 1 + width(x_label));
    const title_lines: []const Str = if (title.len > 0) try c.wrapLines(a, title, @min(w, ctx.cols)) else &.{};
    if (title_lines.len > 0) w = @max(w, c.measureLines(title_lines)[0]);

    const y_lbl_rows: usize = @intFromBool(y_label.len > 0);
    const x_lbl_rows: usize = @intFromBool(x_label.len > 0);
    const outside_plot = title_lines.len + y_lbl_rows + 2 + x_lbl_rows;
    // Leave distinct rows for all three ticks; do not crop a finished plot.
    const plot_h: usize = @min(10, ctx.rows -| outside_plot);
    if (plot_h < 3) return ctx.heightExceeded();
    const total_h = plot_h + outside_plot;
    var g = try Grid.init(ctx, w, total_h);

    g.owner = model.title.element;
    for (title_lines, 0..) |tl, row| g.write((w - width(tl)) / 2, row, tl, .title);
    g.owner = model.axes[1];
    const plot_top = title_lines.len + y_lbl_rows;
    if (y_label.len > 0) g.write(0, title_lines.len, y_label, .edgeLabel);

    // Draw Y axis and ticks.
    for (0..plot_h) |r| g.put(axis_x, plot_top + r, "│", .border);
    const mid_row = plot_h / 2;
    g.write(y_axis_w - width(tick_top), plot_top, tick_top, .edgeLabel);
    g.put(axis_x, plot_top, "┤", .border);
    g.write(y_axis_w - width(tick_mid), plot_top + mid_row, tick_mid, .edgeLabel);
    g.put(axis_x, plot_top + mid_row, "┤", .border);
    g.write(y_axis_w - width(tick_bot), plot_top + plot_h - 1, tick_bot, .edgeLabel);
    g.put(axis_x, plot_top + plot_h - 1, "┤", .border);

    // Draw X axis and category labels.
    g.owner = model.axes[0];
    const axis_y = plot_top + plot_h;
    g.put(axis_x, axis_y, "└", .border);
    g.line(axis_x + 1, axis_x + 1 + plot_w, axis_y, "─", .border);
    const centers = try a.alloc(usize, n);
    for (categories, 0..) |cat, i| {
        const slot_start = axis_x + 2 + i * slot_w;
        const center = slot_start + (slot_w - 1) / 2;
        centers[i] = center;
        g.put(center, axis_y, "┴", .border);
        const cw = width(cat);
        const lx = if (center >= cw / 2) @max(axis_x + 1, center - cw / 2) else axis_x + 1;
        g.write(lx, axis_y + 1, cat, .text);
    }
    if (x_label.len > 0) {
        const x_center = axis_x + 1 + plot_w / 2;
        const lw = width(x_label);
        g.write(if (x_center >= lw / 2) x_center - lw / 2 else 0, axis_y + 2, x_label, .edgeLabel);
    }

    // Draw bar series first (1/8 vertical sub-cell precision), then line series on top.
    const blocks = [_]Str{ " ", "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█" };
    const group_glyphs = [_]Str{ "█", "▓", "▒" };
    const single_bar_w: usize = if (slot_w >= 5) 3 else if (slot_w >= 3) 2 else 1;
    const span_y = y_max - y_min;
    var bar_idx: usize = 0;
    for (series) |ser| {
        if (ser.kind != .bar) continue;
        g.owner = ser.element;
        defer bar_idx += 1;
        for (ser.values, 0..) |v, i| {
            const clamped = std.math.clamp(v, y_min, y_max);
            const norm = (clamped - y_min) / span_y;
            const total_eighths: usize = @intFromFloat(@round(norm * @as(f64, @floatFromInt(plot_h * 8))));
            const full_rows = total_eighths / 8;
            const rem = total_eighths % 8;
            if (bar_count <= 1) {
                const bx0 = centers[i] - (single_bar_w - 1) / 2;
                for (0..full_rows) |r| g.line(bx0, bx0 + single_bar_w, axis_y - 1 - r, "█", .edge);
                if (rem > 0 and full_rows < plot_h) g.line(bx0, bx0 + single_bar_w, axis_y - 1 - full_rows, blocks[rem], .edge);
            } else {
                const group_start = centers[i] -| (bar_count / 2);
                const bx = @max(axis_x + 1, group_start + bar_idx);
                const glyph = group_glyphs[bar_idx % group_glyphs.len];
                for (0..full_rows) |r| g.put(bx, axis_y - 1 - r, glyph, .edge);
                if (rem > 0 and full_rows < plot_h) g.put(bx, axis_y - 1 - full_rows, if (bar_idx == 0) blocks[rem] else glyph, .edge);
            }
        }
    }

    var line_idx: usize = 0;
    for (series) |ser| {
        if (ser.kind != .line) continue;
        g.owner = ser.element;
        const marker: Str = if (line_idx == 0) "●" else "◆";
        line_idx += 1;
        const pts_y = try a.alloc(usize, n);
        for (ser.values, 0..) |v, i| {
            const clamped = std.math.clamp(v, y_min, y_max);
            const norm = (clamped - y_min) / span_y;
            const row_from_bot: usize = @intFromFloat(@round(norm * @as(f64, @floatFromInt(plot_h - 1))));
            pts_y[i] = axis_y - 1 - row_from_bot;
        }
        for (0..n) |i| {
            if (i + 1 < n) {
                const x0 = centers[i];
                const x1 = centers[i + 1];
                const y0 = pts_y[i];
                const y1 = pts_y[i + 1];
                if (x1 > x0 + 1) {
                    const dx = x1 - x0;
                    for (1..dx) |step| {
                        const x = x0 + step;
                        const y_f = @as(f64, @floatFromInt(y0)) +
                            (@as(f64, @floatFromInt(y1)) - @as(f64, @floatFromInt(y0))) *
                                @as(f64, @floatFromInt(step)) / @as(f64, @floatFromInt(dx));
                        const y: usize = @intFromFloat(@round(y_f));
                        const seg_glyph: Str = if (y0 == y1) "─" else if (y1 < y0) "╱" else "╲";
                        if (g.at(x, y).role == .none) g.put(x, y, seg_glyph, .edgeLabel);
                    }
                }
            }
            g.put(centers[i], pts_y[i], marker, .edgeLabel);
        }
    }
    return g;
}
