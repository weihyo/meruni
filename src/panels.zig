//! Pack independent boxes in source order. First keep the diagram's natural
//! spacing. Only compact or wrap rows when the viewport or cell budget binds.
const std = @import("std");
const c = @import("common.zig");

const Point = struct { x: usize, y: usize };
const Solution = struct { grid: c.Grid, origins: []const Point };
const Options = struct {
    vertical: bool,
    center: bool = false,
    // Space reserved by the caller for notes above the panels.
    header: [2]usize = .{ 0, 0 },
};

fn fits(ctx: *c.Ctx, w: usize, h: usize, header: [2]usize) bool {
    const width = @max(w, header[0]);
    if (width > ctx.cols) return false;
    if (h > ctx.rows -| header[1]) {
        ctx.work.height_rejected = true;
        return false;
    }
    if (h > ctx.limits.max_cells / width -| header[1]) {
        ctx.work.stopped = .cells;
        return false;
    }
    return true;
}

/// Both state and relation layouts supply measured boxes (w, h). They own
/// the contents and styling; this module only chooses translations.
pub fn arrange(ctx: *c.Ctx, boxes: anytype, options: Options) c.Err!Solution {
    const origins = try ctx.a.alloc(Point, boxes.len);
    for (0..3) |attempt| {
        const natural = attempt == 0;
        const vertical = if (attempt == 2) !options.vertical else options.vertical;
        if (vertical and attempt == 1) continue; // natural columns already have one-row gaps
        if (!natural) try ctx.work.candidate();
        var w: usize = 0;
        var h: usize = 0;
        var pos: usize = 0;
        for (boxes, origins) |box, *pt| {
            const indent: usize = if (natural and !vertical) (if (options.center) box.w % 2 else 1) else 0;
            pt.* = if (vertical) .{ .x = 0, .y = pos } else .{ .x = pos + indent, .y = 0 };
            w = @max(w, pt.x + box.w);
            h = @max(h, pt.y + box.h);
            pos += if (vertical) box.h + 1 else box.w + @as(usize, if (natural) 3 else 1);
        }
        if (!fits(ctx, w, h, options.header)) continue;
        if (!vertical and natural and options.center) {
            for (boxes, origins) |box, *pt| pt.y = (h - box.h) / 2;
        }
        return .{ .grid = try c.Grid.init(ctx, w, h), .origins = origins };
    }
    if (boxes.len <= 2) return error.TooWide;

    // Minimize the height of each prefix over all legal last rows. This also
    // handles tall/short neighbors that greedy wrapping would split badly.
    try ctx.work.candidate();
    const Prefix = struct {
        start: usize = 0,
        width: usize = 0,
        height: usize = std.math.maxInt(usize),
    };
    const best = try ctx.a.alloc(Prefix, boxes.len + 1);
    best[0] = .{ .height = 0 };
    for (1..best.len) |end| {
        try ctx.work.check();
        best[end] = .{};
        var start = end;
        var w: usize = 0;
        var h: usize = 0;
        while (start != 0) {
            start -= 1;
            const box = boxes[start];
            if (w != 0) w += 1;
            w += box.w;
            if (w > ctx.cols) break;
            h = @max(h, box.h);
            const prev = best[start];
            const height = prev.height + h + @as(usize, @intFromBool(start != 0));
            const width = @max(prev.width, w);
            if (height > best[end].height or (height == best[end].height and width >= best[end].width)) continue;
            best[end] = .{ .start = start, .width = width, .height = height };
        }
        if (best[end].height == std.math.maxInt(usize)) return error.TooWide;
    }
    const result = best[boxes.len];
    if (!fits(ctx, result.width, result.height, options.header)) return error.TooWide;
    var end = boxes.len;
    while (end != 0) {
        const start = best[end].start;
        const y = best[start].height + @as(usize, @intFromBool(start != 0));
        var x: usize = 0;
        for (boxes[start..end], origins[start..end]) |box, *pt| {
            pt.* = .{ .x = x, .y = y };
            x += box.w + 1;
        }
        end = start;
    }
    return .{ .grid = try c.Grid.init(ctx, result.width, result.height), .origins = origins };
}
