//! Acyclic flowcharts with unequal branches. One outside lane spans all the
//! intervening ranks of a long edge; it never becomes a node or a new edge.
const std = @import("std");
const c = @import("common.zig");
const rt = @import("route.zig");
const paths = @import("paths.zig");

// Across a horizontal flow these are the upper and lower sides.
pub const Side = enum { left, local, right };

pub const Lane = struct {
    side: Side = .local,
    cross: usize = 0,
    lines: []const c.Str = &.{},
    anchor: usize = 0,
    left: bool = false,
    exit: usize = 0,
    entry: usize = 0,

    // Turns and port captions belong in the gap, not in the space
    // above or below a shorter, centered member of the rank.
    fn inset(slack: usize, after: bool) usize {
        return if (after) slack - slack / 2 else slack / 2;
    }

    pub fn offsetTurns(lane: *Lane, from: rt.Rect, to: rt.Rect, extent: []const usize, dir: usize) void {
        const hor = dir % 2 == 0;
        if (lane.exit > 0) lane.exit += inset(extent[from.rank] - from.along(hor), dir < 2);
        if (lane.entry > 0) lane.entry += inset(extent[to.rank] - to.along(hor), dir >= 2);
    }

    // Check the whole block before writing any part of the caption.
    pub fn caption(lane: Lane, g: *c.Grid, rects: []const rt.Rect, extent: []const usize, edge: rt.Edge) bool {
        const box = rects[lane.anchor];
        const height = extent[box.rank];
        const top = box.y - (height - box.h) / 2;
        const n = lane.lines.len;
        const y = if (lane.side != .local)
            top + (height - n) / 2
        else if (box.y < rects[if (lane.anchor == edge.from) edge.to else edge.from].y)
            top + height
        else
            top - n;
        const w = c.measureLines(lane.lines)[0];
        if (lane.left and lane.cross <= w) return false;
        const x = if (lane.left) lane.cross - w - 1 else lane.cross + 2;
        if (x + w > g.w or y + n > g.h) return false;
        for (y..y + n) |row| {
            if (g.at(lane.cross, row).owners.first != edge.element) return false;
            for (x -| 1..@min(x + w + 1, g.w)) |col| if (g.at(col, row).role != .none) return false;
        }
        for (lane.lines, 0..) |line, i| g.caption(x, y + i, line, edge.style);
        return true;
    }
};

const Degree = struct {
    in: usize = 0,
    out: usize = 0,
    fork: ?usize = null,

    // Keep arms that land on this rank from the same distant fork
    // together. Otherwise a local arm between them would cut off a lane.
    fn group(degrees: []const Degree, row: []usize) void {
        if (row.len < 3) return;
        const left = degrees[row[0]].fork;
        const right = degrees[row[row.len - 1]].fork;
        if (left == null and right == null) return;
        const Order = struct {
            degrees: []const Degree,
            left: ?usize,
            right: ?usize,

            fn side(o: @This(), id: usize) Side {
                const fork = o.degrees[id].fork orelse return .local;
                return if (fork == o.left) .left else if (fork == o.right) .right else .local;
            }
            fn less(o: @This(), u: usize, v: usize) bool {
                return @backingInt(o.side(u)) < @backingInt(o.side(v));
            }
        };
        std.mem.sort(usize, row, Order{ .degrees = degrees, .left = left, .right = right }, Order.less);
    }
};

const Skip = struct {
    index: usize,
    span: usize,
    inset: usize,

    fn insideFirst(_: void, u: Skip, v: Skip) bool {
        if (u.span != v.span) return u.span < v.span;
        return u.inset > v.inset;
    }
};

pub const Plan = struct {
    rects: []rt.Rect,
    ranks: []const c.List(usize),
    lanes: []Lane,
    skips: []const Skip,
    hor: bool,

    pub fn init(a: c.Alloc, rects: []rt.Rect, edges: []const rt.Edge, last: usize, hor: bool) !?Plan {
        var skips = false;
        for (edges) |e| {
            if (e.line == .invisible or rects[e.from].rank >= rects[e.to].rank) return null;
            if (rects[e.from].rank + 1 < rects[e.to].rank) skips = true;
        }
        if (!skips) return null;

        // Move only the slack of a serial arm. Working backwards keeps the
        // arm contiguous at its join without moving roots, forks or joins.
        const degree = try a.alloc(Degree, rects.len);
        @memset(degree, .{});
        for (edges) |e| {
            degree[e.from].out += 1;
            degree[e.to].in += 1;
        }
        var rank = last;
        while (rank > 0) {
            rank -= 1;
            for (edges) |e| {
                const d = degree[e.from];
                if (rects[e.from].rank == rank and d.in == 1 and d.out == 1)
                    rects[e.from].rank = rects[e.to].rank - 1;
            }
        }

        const ranks = try rt.orderRanks(a, edges, rects, last);
        for (edges) |e| {
            if (rects[e.from].rank + 1 < rects[e.to].rank and degree[e.to].in == 1)
                degree[e.to].fork = e.from;
        }
        for (ranks) |row| Degree.group(degree, row.items);
        const lanes = try a.alloc(Lane, edges.len);
        @memset(lanes, .{});
        var skips_list: c.List(Skip) = .empty;
        // Assign constrained sides first. Arms from a common fork can
        // nest, but unrelated overlapping intervals need opposite sides.
        for ([_]bool{ false, true }) |flexible| {
            for (edges, lanes, 0..) |e, *lane, i| {
                const lo = rects[e.from].rank;
                const hi = rects[e.to].rank;
                if (lo + 1 == hi) continue;
                const from = ranks[lo].items;
                const to = ranks[hi].items;
                const sibling = degree[e.to].fork == e.from;
                var left = from[0] == e.from and (to[0] == e.to or (sibling and degree[to[0]].fork == e.from));
                var right = from[from.len - 1] == e.from and
                    (to[to.len - 1] == e.to or (sibling and degree[to[to.len - 1]].fork == e.from));
                if ((left and right) != flexible) continue;
                for (skips_list.items) |skip| {
                    const other = edges[skip.index];
                    // A shared destination belongs to the merge router.
                    if (!hor and other.to == e.to) return null;
                    if (other.from == e.from or rects[other.from].rank >= hi or rects[other.to].rank <= lo) continue;
                    if (lanes[skip.index].side == .left) left = false else right = false;
                }
                lane.side = if (right) .right else if (left) .left else return null;
                const pos = std.mem.findScalar(usize, to, e.to).?;
                try skips_list.append(a, .{ .index = i, .span = hi - lo, .inset = if (right) to.len - 1 - pos else pos });
                if (!hor and e.label.len != 0) lane.lines = try c.wrapLines(a, e.label, paths.max_inline_width);
            }
        }
        std.mem.sort(Skip, skips_list.items, {}, Skip.insideFirst);
        return .{ .rects = rects, .ranks = ranks, .lanes = lanes, .skips = skips_list.items, .hor = hor };
    }

    // Compute clearances in the relaxed coordinates. Keep the lane straight
    // through every intermediate rank, but reserve caption space only once.
    pub fn place(plan: Plan, temp: c.Alloc, edges: []const rt.Edge, xs: []usize, extent: []usize, f: usize) !usize {
        // Temporary headroom for nested lanes to the left of the origin.
        const pad = plan.skips.len * (paths.max_inline_width + 3);
        const clearance: usize = if (plan.hor) 1 else 2;
        var first: usize = pad;
        var end: usize = pad;
        for (xs, plan.rects) |*x, r| {
            x.* += pad;
            end = @max(end, x.* + r.across(plan.hor));
        }
        // Each nested lane becomes the next obstacle on its side. Once
        // the span ends, later ranks can reuse the same column or row.
        const Bounds = struct { left: usize, right: usize };
        const bounds = try temp.alloc(Bounds, plan.ranks.len);
        for (plan.ranks, bounds) |row, *bound| {
            const right = row.getLast();
            bound.* = .{ .left = xs[row.items[0]], .right = xs[right] + plan.rects[right].across(plan.hor) - 1 };
        }
        for (plan.skips) |skip| {
            const e = edges[skip.index];
            const lane = &plan.lanes[skip.index];
            const from = plan.rects[e.from];
            const to = plan.rects[e.to];
            const right = lane.side == .right;
            const out_count = from.count[f];
            const stride = from.portStride(plan.hor, out_count, true);
            const port_span = (out_count -| 1) * stride + 1;
            const u = xs[e.from] + (from.across(plan.hor) - port_span) / 2 + if (right) port_span - 1 else 0;
            const v = xs[e.to] + (to.across(plan.hor) - 1) / 2;
            const width = c.measureLines(lane.lines)[0];
            if (width > paths.max_inline_width) return c.layout;
            var label_bound: ?usize = null;
            var x = if (to.count[f ^ 2] == 1) v else u;
            const span = bounds[from.rank + 1 .. to.rank];
            for (span, from.rank + 1..) |bound, k| {
                const limit = if (right) bound.right + clearance else bound.left - clearance;
                x = if (right) @max(x, limit) else @min(x, limit);
                if (lane.lines.len == 0) continue;
                const needed = if (right) limit + width + 1 else limit - width - 1;
                if (label_bound == null or (if (right) needed < label_bound.? else needed > label_bound.?)) {
                    label_bound = needed;
                    lane.anchor = plan.ranks[k].items[0];
                }
            }
            if (lane.lines.len > 0) {
                const bound = label_bound orelse return c.layout;
                x = if (right) @max(x, bound) else @min(x, bound);
                lane.left = right;
                const rank = plan.rects[lane.anchor].rank;
                extent[rank] = @max(extent[rank], lane.lines.len);
            }
            for (span) |*bound| {
                if (right) bound.right = x else bound.left = x;
            }
            lane.cross = x;
            first = @min(first, x);
            end = @max(end, x + 1);
        }
        for (xs) |*x| x.* -= first;
        for (plan.lanes) |*lane| {
            if (lane.side != .local) lane.cross -= first;
        }
        return end - first;
    }

    // Disjoint turns can share a slot. Of two overlapping turns in
    // the same direction, the one farther along must turn first.
    const Turn = struct {
        gap: usize,
        from: usize,
        to: usize,
        slot: *usize,

        fn less(_: void, p: Turn, q: Turn) bool {
            if (p.gap != q.gap) return p.gap < q.gap;
            const right = p.from < p.to;
            if (right != (q.from < q.to)) return right;
            return if (right) p.from > q.from else p.from < q.from;
        }
    };

    pub fn space(plan: Plan, a: c.Alloc, edges: []const rt.Edge, ports: []const rt.Port, gaps: []usize, extent: []const usize, width: usize, dir: usize) !void {
        @memset(gaps, 2);
        var turns: c.List(Turn) = .empty;
        for (edges, ports, plan.lanes) |e, p, *lane| {
            const start = p.a.across(plan.hor);
            const end = p.b.across(plan.hor);
            const x = if (lane.side == .local) end else lane.cross;
            if (start != x) try turns.append(a, .{ .gap = plan.rects[e.from].rank, .from = start, .to = x, .slot = &lane.exit });
            if (x != end) try turns.append(a, .{ .gap = plan.rects[e.to].rank - 1, .from = x, .to = end, .slot = &lane.entry });
        }
        std.mem.sort(Turn, turns.items, {}, Turn.less);
        var start: usize = 0;
        for (turns.items, 0..) |turn, i| {
            if (turns.items[start].gap != turn.gap) start = i;
            turn.slot.* = 1;
            for (turns.items[start..i]) |prev| {
                if (@max(turn.from, turn.to) < @min(prev.from, prev.to) or
                    @max(prev.from, prev.to) < @min(turn.from, turn.to)) continue;
                turn.slot.* = @max(turn.slot.*, prev.slot.* + 1);
            }
            gaps[turn.gap] = @max(gaps[turn.gap], turn.slot.* + 2);
        }
        // Entry distances count back from the destination port.
        for (edges, plan.lanes) |e, *lane| {
            if (lane.entry > 0) lane.entry = gaps[plan.rects[e.to].rank - 1] - 1 - lane.entry;
        }
        if (plan.hor) {
            plan.horizontalGaps(edges, gaps, extent, dir);
        } else {
            try plan.localCaptions(a, edges, ports, gaps, width);
        }
    }

    fn horizontalGaps(plan: Plan, edges: []const rt.Edge, gaps: []usize, extent: []const usize, dir: usize) void {
        for (gaps) |*gap| gap.* = @max(4, gap.*);
        for (edges, plan.lanes) |e, lane| {
            if (lane.side != .local or e.label.len == 0) continue;
            const lw = paths.inlineWidth(e.label);
            if (lw == 0) continue;
            const from = plan.rects[e.from];
            const to = plan.rects[e.to];
            const k = from.rank;
            const inset_from = Lane.inset(extent[k] - from.w, dir < 2);
            const inset_to = Lane.inset(extent[k + 1] - to.w, dir >= 2);
            const tip: usize = @intFromBool(e.head != .none);
            const need = lw + paths.embed_padding + tip;
            if (lane.exit == 0) {
                gaps[k] = @max(gaps[k], need -| (inset_from + inset_to));
            } else if (inset_from + lane.exit < lw + paths.embed_padding) {
                gaps[k] = @max(gaps[k], (need + lane.exit + 1) -| inset_to);
            }
        }
        // A bypass has one straight run across all intervening ranks.
        // Count both end turns and let existing boxes and gaps pay for
        // the caption before adding any space, starting with short spans.
        for (plan.skips) |skip| {
            const e = edges[skip.index];
            if (e.label.len == 0) continue;
            const lane = plan.lanes[skip.index];
            const lo = plan.rects[e.from].rank;
            const hi = plan.rects[e.to].rank;
            var span = gaps[lo];
            for (lo + 1..hi) |rk| span += extent[rk] + gaps[rk];
            const needed = c.width(e.label) + paths.embed_padding + lane.exit + lane.entry + 2;
            gaps[(lo + hi) / 2] += needed -| span;
        }
    }

    // A local caption can use either port. In the first and last row
    // of a gap all wires are vertical, even if they turn in between.
    const Slot = struct {
        room: usize = 0,
        left: bool = false,
        source: bool = false,

        fn measure(plan: Plan, edges: []const rt.Edge, ports: []const rt.Port, width: usize, gap: usize, x: usize, source: bool) Slot {
            var left = x;
            var right = width - x - 1;
            for (edges, ports, plan.lanes) |e, p, lane| {
                const lo = plan.rects[e.from].rank;
                const hi = plan.rects[e.to].rank;
                if (lo > gap or hi <= gap) continue;
                const col = if (source and lo == gap) p.a.x else if (!source and hi == gap + 1) p.b.x else lane.cross;
                if (col < x) left = @min(left, x - col -| 2);
                if (col > x) right = @min(right, col - x -| 2);
            }
            return .{ .room = @max(left, right), .left = left > right, .source = source };
        }
    };

    fn localCaptions(plan: Plan, a: c.Alloc, edges: []const rt.Edge, ports: []const rt.Port, gaps: []usize, width: usize) !void {
        const Stubs = struct { before: usize = 1, after: usize = 1 };
        const stubs = try a.alloc(Stubs, gaps.len);
        @memset(stubs, .{});
        for (edges, ports, plan.lanes) |e, p, *lane| {
            if (lane.side != .local or e.label.len == 0) continue;
            const k = plan.rects[e.from].rank;
            const start = Slot.measure(plan, edges, ports, width, k, p.a.x, true);
            const end = Slot.measure(plan, edges, ports, width, k, p.b.x, false);
            const slot = if (start.room > end.room) start else end;
            const label = c.width(e.label);
            if (label <= @min(slot.room, paths.max_inline_width)) continue;
            const room = @min(slot.room -| 1, paths.max_inline_width);
            if (room < 2) continue;
            // Balance the two lines where possible. Do not split a word
            // just to balance the lines or add rows just for symmetry.
            const half = @max((label + 1) / 2, c.wordWidth(e.label) orelse 0);
            const target = @min(room, half + half % 2);
            lane.lines = try c.wrapLines(a, e.label, target);
            if (target < room and lane.lines.len > 2) lane.lines = try c.wrapLines(a, e.label, room);
            lane.cross = if (slot.source) p.a.x else p.b.x;
            lane.anchor = if (slot.source) e.from else e.to;
            lane.left = slot.left;
            const stub = if (slot.source) &stubs[k].before else &stubs[k].after;
            stub.* = @max(stub.*, lane.lines.len);
        }
        for (plan.lanes, edges) |*lane, e| {
            const lo = plan.rects[e.from].rank;
            const hi = plan.rects[e.to].rank - 1;
            if (lane.exit > 0) lane.exit += stubs[lo].before - 1;
            if (lane.entry > 0) lane.entry += stubs[hi].after - 1;
        }
        for (gaps, stubs) |*gap, stub| {
            gap.* = if (gap.* == 2) @max(2, stub.before, stub.after) else gap.* - 2 + stub.before + stub.after;
        }
    }
};
