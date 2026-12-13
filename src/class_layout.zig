//! Class-only Sugiyama layout. Keep the parsed boxes and links immutable:
//! candidates may change the ports, whitespace and line breaks, not ownership.
const std = @import("std");
const c = @import("common.zig");
const paths = @import("paths.zig");
const route = @import("route.zig");
const Box = @import("relations.zig").Box;
const Link = @import("relations.zig").Link;
const Grid = c.Grid;
const Str = c.Str;
const width = c.width;
const Stroke = @import("stroke.zig").Stroke;

// Class relationships have two independent decorations. Rank by the parent,
// owner or arrow source, but always draw the marks and cards at their own ends.
fn parentEnd(l: Link) usize {
    if (l.marks[0] == .arrow and l.marks[1] == .none) return 1;
    return switch (l.marks[1]) {
        .triangle, .diamond, .hollow, .socket => 1,
        else => 0,
    };
}

const ClassBand = struct {
    depth: usize = 0,
    pad: [2]usize = .{ 1, 1 },
    edges: c.List(usize) = .empty,
    shift: usize = 0,

    // Two unrelated opposite stubs on the same axis could meet before
    // their elbows. Keep aligned ranks when possible, otherwise use the
    // first offset that leaves every pair on distinct axes.
    fn nextShift(band: ClassBand, a: c.Alloc, wires: []const ClassWire) !usize {
        const ids = band.edges.items;
        if (ids.len < 2) return band.shift;
        var right = band.shift;
        for (ids) |i| right = @max(right, wires[i].ports[0] + band.shift);
        const blocked = try a.alloc(bool, right + 1);
        @memset(blocked, false);
        for (ids) |i| for (ids) |j| {
            const from = wires[i].ports[0] + band.shift;
            const to = wires[j].ports[1];
            if (i != j and from >= to) blocked[from - to] = true;
        };
        if (!blocked[band.shift]) return band.shift;
        return std.mem.findScalar(bool, blocked, false) orelse blocked.len;
    }

    fn placeWires(band: ClassBand, a: c.Alloc, wires: []ClassWire, next: *ClassBand, start: usize, hor: bool) !usize {
        const ids = band.edges.items;
        next.shift = try band.nextShift(a, wires);
        const tracks = try a.alloc(paths.Track, ids.len);
        var n: usize = 0;
        for (ids) |i| {
            const w = &wires[i];
            w.ports[0] += band.shift;
            w.ports[1] += next.shift;
            if (w.ports[0] == w.ports[1]) continue;
            tracks[n] = .{ .a = w.ports[0], .b = w.ports[1] };
            n += 1;
        }
        // With no turns, cards can sit above the line and the verb in it.
        if (hor and n == 0) {
            var span: usize = 0;
            for (ids) |i| {
                const w = &wires[i];
                w.direct = true;
                const l = w.link;
                const tips = @as(usize, @intFromBool(l.marks[0] != .none)) + @intFromBool(l.marks[1] != .none);
                const caption = if (l.label.len > 0) width(l.label) + 4 + tips else 0;
                span = @max(span, caption, width(l.card[0]) + width(l.card[1]) + 3);
            }
            return start + span;
        }
        const base = start + band.pad[0];
        const lanes = try schedule(a, tracks[0..n]);
        var bent: usize = 0;
        for (ids) |i| {
            const w = &wires[i];
            w.lane = base;
            if (w.ports[0] != w.ports[1]) {
                w.lane += tracks[bent].slot;
                bent += 1;
            }
            w.caption_row = if (w.caption == 0) base - 1 else base + lanes;
        }
        return base + lanes + band.pad[1];
    }

    // Order bends before packing. Packing first can force the left and right
    // arms of a fan to bend in opposite orders, introducing avoidable crossings.
    fn schedule(a: c.Alloc, tracks: []paths.Track) !usize {
        if (tracks.len < 2) return tracks.len;
        _ = try paths.schedule(a, tracks, false);
        const order = try a.alloc(usize, tracks.len);
        for (tracks, 0..) |t, i| order[t.slot] = i;
        var lanes: usize = 0;
        for (order, 0..) |i, k| {
            const t = &tracks[i];
            t.slot = 0;
            for (order[0..k]) |j| {
                const prev = tracks[j];
                if (@max(prev.a, prev.b) + 1 < @min(t.a, t.b) or @max(t.a, t.b) + 1 < @min(prev.a, prev.b)) continue;
                t.slot = @max(t.slot, prev.slot + 1);
            }
            lanes = @max(lanes, t.slot + 1);
        }
        return lanes;
    }
};

const ClassWire = struct {
    link: *const Link,
    first: usize,
    direct: bool = false,
    caption: usize = 0,
    caption_row: usize = 0,
    ports: [2]usize = undefined,
    lane: usize = 0,

    fn label(w: ClassWire, side: usize) Str {
        return if (side == w.caption) w.link.label else "";
    }

    fn clearance(w: ClassWire, side: usize, hor: bool) usize {
        if (hor) return 2;
        const n = @max(width(w.label(side)), width(w.link.card[w.first ^ side]));
        return if (n == 0) 2 else n + 3;
    }

    fn gate(g: *Grid, x: usize, y: usize, before: bool) void {
        const opposite: Stroke = if (before) .west else .east;
        const joint = if (g.at(x, y).stroke == opposite) "┼" else if (before) "├" else "┤";
        g.put(x, y, joint, .border);
    }

    fn drawDirect(w: ClassWire, g: *Grid, rs: []const route.Rect) void {
        const l = w.link;
        const left = rs[l.ends[w.first]];
        const right = rs[l.ends[1 - w.first]];
        const x = left.x + left.w;
        const end = right.x;
        const y = w.ports[0];
        g.line(x, end, y, l.stroke(true), .edge);
        for (0..2) |side| {
            const k = w.first ^ side;
            const mark = l.marks[k];
            const card = l.card[k];
            if (mark == .none) {
                gate(g, if (side == 0) x - 1 else end, y, side == 0);
            } else g.put(if (side == 0) x else end - 1, y, mark.glyph(true, side == 0), .edge);
            g.write(if (side == 0) x + 1 else end - 1 - width(card), y - 1, card, .edgeLabel);
        }
        const tw = width(l.label);
        if (tw == 0) return;
        const lo = x + @intFromBool(l.marks[w.first] != .none);
        const hi = end - @intFromBool(l.marks[1 - w.first] != .none);
        if (!paths.embed(g, lo + (hi - lo - tw - 2) / 2, y, l.label, tw, null)) g.overflow = true;
    }

    fn draw(w: ClassWire, g: *Grid, rs: []const route.Rect, hor: bool) void {
        g.owner = w.link.element;
        if (w.direct) return w.drawDirect(g, rs);
        const bent = w.ports[0] != w.ports[1];
        for (w.ports, 0..) |p, side| {
            const k = w.first ^ side;
            const r = rs[w.link.ends[k]];
            const start = if (hor) r.x else r.y;
            const before = side == 0;
            const bound = if (before) start + (if (hor) r.w else r.h) else start;
            const lo = if (before) bound else w.lane + @intFromBool(bent);
            const hi = if (before) w.lane else bound;
            const border = if (before) bound - 1 else bound;
            const tip = if (before) bound else bound - 1;
            const mark = w.link.marks[k];
            const card = w.link.card[k];
            const text = w.label(side);
            const low = p < w.ports[1 - side];
            if (hor) {
                g.line(lo, hi, p, w.link.stroke(true), .edge);
                if (bent) g.put(w.lane, p, if (before) (if (low) "┐" else "┘") else if (low) "┌" else "└", .edge);
                if (mark == .none) {
                    gate(g, border, p, before);
                } else g.put(tip, p, mark.glyph(true, before), .edge);
                const cw = width(card);
                const tw = width(text);
                const skip = if (cw == 0) 0 else cw + 2;
                if (cw > 0) g.write(if (before) bound + 1 else bound - 1 - cw, p - 1, card, .edgeLabel);
                if (tw > 0) g.write(if (before) bound + 1 + skip else bound - 1 - skip - tw, p - 1, text, .edgeLabel);
            } else {
                for (lo..hi) |y| g.put(p, y, w.link.stroke(false), .edge);
                if (bent) g.put(p, w.lane, if (before) (if (low) "└" else "┘") else if (low) "┌" else "┐", .edge);
                if (mark == .none) g.put(p, border, if (before) "┬" else "┴", .border) else g.put(p, tip, mark.glyph(false, before), .edge);
                g.write(p + 2, tip, card, .edgeLabel);
                g.write(p + 2, w.caption_row, text, .edgeLabel);
            }
        }
    }
};

// Snap a pair of facing ports into their common interval. Never pass a
// neighboring port, steal its caption space, or place a joint on a corner.
fn straighten(band: ClassBand, wires: []ClassWire, rs: []const route.Rect, hor: bool) void {
    for (band.edges.items) |i| {
        const w = &wires[i];
        if (w.ports[0] == w.ports[1]) continue;
        var lo = @min(w.ports[0], w.ports[1]);
        var hi = @max(w.ports[0], w.ports[1]);
        for (w.ports, 0..) |p, side| {
            const k = w.first ^ side;
            const r = rs[w.link.ends[k]];
            const start = if (hor) r.y else r.x;
            const size = if (hor) r.h else r.w;
            const inset: usize = if (!hor and size >= 8) 2 else 1;
            lo = @max(lo, start + inset, p -| (size / 3));
            hi = @min(hi, start + size - 1 - inset, p + size / 3);
            const reach = w.clearance(side, hor);
            if (reach > 2) for (rs) |other| {
                if (other.rank == r.rank and other.x > start) hi = @min(hi, other.x -| (reach - 2));
            };
            for (band.edges.items) |j| {
                if (j == i) continue;
                const q = wires[j].ports[side];
                if (q < p) lo = @max(lo, q + wires[j].clearance(side, hor)) else hi = @min(hi, q -| reach);
            }
        }
        if (lo <= hi) w.ports = @splat((lo + hi) / 2);
    }
}

// A return, shortcut or self-loop needs an unobstructed path to the rim.
// Disjoint intervals share a lane. Overlapping ones use opposite sides.
const Arc = struct {
    link: *const Link,
    high: bool,
    lo: usize,
    hi: usize,

    fn plan(l: *const Link, rs: []route.Rect, rows: []const c.List(usize), prior: []const Arc, hor: bool, rim: *[2]usize) ?Arc {
        const u, const v = l.ends;
        const lo = @min(rs[u].rank, rs[v].rank);
        const hi = @max(rs[u].rank, rs[v].rank);
        const a = width(l.card[0]);
        const b = width(l.card[1]);
        const caption = width(l.label);
        side: for ([_]bool{ true, false }) |high| {
            for (l.ends) |id| {
                const row = rows[rs[id].rank].items;
                if (id != row[if (high) row.len - 1 else 0]) continue :side;
            }
            for (prior) |other| {
                if (high == other.high and lo <= other.hi and other.lo <= hi) continue :side;
            }
            if (hor) {
                if (u == v) {
                    rs[u].w = @max(rs[u].w, caption + 7, a + b + 7);
                } else {
                    rs[u].w = @max(rs[u].w, a + 3);
                    rs[v].w = @max(rs[v].w, b + 3);
                }
            } else if (u == v) rs[u].h = @max(rs[u].h, 6);
            const depth = &rim[@intFromBool(high)];
            depth.* = @max(depth.*, if (hor) 2 else @max(4, a + 2, b + 2, caption + 2) + 1);
            return .{ .link = l, .high = high, .lo = lo, .hi = hi };
        }
        return null;
    }

    fn captionAt(g: *Grid, x: usize, y: usize, text: Str) bool {
        if (x + width(text) > g.w or y >= g.h) return false;
        for (x..x + width(text)) |i| if (g.at(i, y).role != .none) return false;
        g.write(x, y, text, .edgeLabel);
        return true;
    }

    fn draw(arc: Arc, g: *Grid, rs: []const route.Rect, hor: bool) bool {
        const l = arc.link;
        g.owner = l.element;
        const high = arc.high;
        const track = if (high) (if (hor) g.h else g.w) - 1 else 0;
        const loop = l.ends[0] == l.ends[1];
        var ports: [2]usize = undefined;
        for (l.ends, 0..) |id, k| {
            const r = rs[id];
            const start = if (hor) r.x else r.y;
            const size = if (hor) r.w else r.h;
            const edge = if (hor) r.y else r.x;
            const border = if (high) edge + (if (hor) r.h else r.w) - 1 else edge;
            const tip = if (high) border + 1 else border - 1;
            const card = l.card[k];
            const cw = width(card);
            const p = start + if (loop) (if (k == 0) 1 else size - 2) else if (hor) @min((size - 1) / 2, size - cw - 2) else (size - 1) / 2;
            ports[k] = p;
            for (@min(border, track) + 1..@max(border, track)) |i| {
                const x = if (hor) p else i;
                const y = if (hor) i else p;
                if (g.at(x, y).role != .none) return false;
                g.put(x, y, if (i == tip and l.marks[k] != .none) l.marks[k].glyph(!hor, high) else l.stroke(!hor), .edge);
            }
            if (l.marks[k] == .none) {
                if (hor) g.put(p, border, if (high) "┬" else "┴", .border) else ClassWire.gate(g, border, p, high);
            }
            if (loop and k == 0) {
                const origin = if (l.marks[k] == .none) border else tip;
                if (hor) g.at(p, origin).path_origin = true else g.at(origin, p).path_origin = true;
            }
            if (cw == 0) continue;
            if (hor) {
                const x = if (loop and k == 1) p - cw - 1 else p + 2;
                if (!captionAt(g, x, tip, card)) return false;
            } else if (!captionAt(g, if (high) tip + 1 else tip - cw, p - 1, card)) return false;
        }
        const lo = @min(ports[0], ports[1]);
        const hi = @max(ports[0], ports[1]);
        if (hor) {
            g.put(lo, track, if (high) "└" else "┌", .edge);
            g.put(hi, track, if (high) "┘" else "┐", .edge);
        } else {
            g.put(track, lo, if (high) "┐" else "┌", .edge);
            g.put(track, hi, if (high) "┘" else "└", .edge);
        }
        paths.rail(g, hor, track, ports, l.stroke(hor));
        const tw = width(l.label);
        if (tw == 0) return true;
        if (hor) return hi - lo >= tw + 5 and paths.embed(g, lo + (hi - lo - tw - 1) / 2, track, l.label, tw, null);
        return captionAt(g, if (high) track - tw - 1 else track + 2, (lo + hi) / 2, l.label);
    }
};

const Mode = enum {
    normal,
    tight,
    slim,
    methods,
    wrap,
    compact,
    narrow,

    fn fold(m: Mode) bool {
        return m == .methods or m == .wrap or m == .compact or m == .narrow;
    }
    fn inset(m: Mode) bool {
        return m == .slim or m == .compact or m == .narrow;
    }
};

// Prefer the boundary between a declaration and its name or return type.
// The last resort may split a parameter list but never a generic type.
// Keep slices of the original input: the planning arena is temporary.
fn splitMember(s: Str, params: bool) ?[2]Str {
    var angles: usize = 0;
    var parens: usize = 0;
    var best: ?usize = null;
    for (s, 0..) |ch, i| switch (ch) {
        '<' => angles += 1,
        '>' => angles -|= 1,
        '(' => {
            parens += 1;
            if (params and angles == 0 and i + 1 < s.len and s[i + 1] != ')') best = i + 1;
        },
        ')' => parens -|= 1,
        ' ' => {
            if (angles != 0 or (!params and parens != 0) or i == 0 or i + 1 == s.len) continue;
            if (best == null or @max(i, s.len - i) < @max(best.?, s.len - best.?)) best = i;
        },
        else => {},
    };
    const at = best orelse return null;
    // A separating space becomes a small indent on the continuation.
    return .{ s[0..at], s[at..] };
}

fn foldMembers(a: c.Alloc, box: *Box, methods_only: bool, params: bool) !void {
    var limit = @max(width(box.name), width(box.kind), width(box.scope), c.measureLines(box.notes)[0]);
    if (methods_only) limit = @max(limit, c.measureLines(box.fields)[0]);
    for ([_][]const Str{ box.fields, box.methods }) |entries| {
        for (entries) |s| {
            const n = if (splitMember(s, params)) |pair| @max(width(pair[0]), width(pair[1])) else width(s);
            limit = @max(limit, n);
        }
    }
    if (limit + 4 >= box.w) return;
    for ([_]*[]const Str{ &box.fields, &box.methods }) |entries| {
        var lines: c.List(Str) = .empty;
        for (entries.*) |s| {
            if (width(s) <= limit) {
                try lines.append(a, s);
            } else try lines.appendSlice(a, &splitMember(s, params).?);
        }
        entries.* = lines.items;
    }
    box.measure();
}

// Ranking, exposed sides and ordering are independent of line wrapping.
// Build each distinct topology once, then size copies of its rectangles.
const Topology = struct {
    rects: []const route.Rect,
    rows: []const c.List(usize),
    edges: []const route.Edge,
    arcs: []const Arc,
    rim: [2]usize,

    fn init(a: c.Alloc, plan: Plan, prefer_sources: bool, alternate: ?Topology) !?Topology {
        const nodes = plan.boxes;
        const hor = plan.hor;
        const ranks = try a.alloc(usize, nodes.len);
        const last = try paths.assignRanks(a, plan.edges, ranks, prefer_sources);
        if (last == 0) return null;
        // Pull independent sources beside the other parents of their first
        // child rather than treating their links as long-range shortcuts.
        for (ranks, 0..) |*rank, i| {
            if (rank.* != 0) continue;
            var first = last + 1;
            for (plan.edges) |e| {
                if (e.from == i and e.to != i) first = @min(first, ranks[e.to]);
            }
            if (first > 1 and first <= last) rank.* = first - 1;
        }
        const rs = try a.alloc(route.Rect, nodes.len);
        for (rs, ranks) |*r, rank| r.* = .{ .rank = if (plan.rev) last - rank else rank };
        if (alternate) |prev| {
            for (prev.rects, rs) |old, new| {
                if (old.rank != new.rank) break;
            } else return null;
        }
        const out: usize = @intFromBool(!hor);
        const in = out + 2;
        var trunk: c.List(route.Edge) = .empty;
        var outside: c.List(*const Link) = .empty;
        for (plan.edges) |original| {
            var e = original;
            if (plan.rev) std.mem.swap(usize, &e.from, &e.to);
            if (rs[e.to].rank == rs[e.from].rank + 1) {
                try trunk.append(a, e);
                rs[e.from].count[out] += 1;
                rs[e.to].count[in] += 1;
            } else try outside.append(a, &plan.links[e.id]);
        }
        const edges = trunk.items;
        const rows = try route.orderRanks(a, edges, rs, last);
        var rim: [2]usize = .{ 0, 0 };
        var arcs: c.List(Arc) = .empty;
        // Give local loops the closest available lane first.
        for ([_]bool{ true, false }) |loops| for (outside.items) |l| {
            if ((l.ends[0] == l.ends[1]) != loops) continue;
            const arc = Arc.plan(l, rs, rows, arcs.items, hor, &rim) orelse return null;
            try arcs.append(a, arc);
        };
        return .{ .rects = rs, .rows = rows, .edges = edges, .arcs = arcs.items, .rim = rim };
    }
};

const Plan = struct {
    boxes: []const Box,
    links: []const Link,
    edges: []const route.Edge,
    hor: bool,
    rev: bool,
    notes: [2]usize,

    fn attempt(plan: Plan, ctx: *c.Ctx, topo: Topology, mode: Mode, snap: bool) c.Err!?Candidate {
        const a = ctx.a;
        const hor = plan.hor;
        const nodes = try a.dupe(Box, plan.boxes);
        const rs = try a.dupe(route.Rect, topo.rects);
        const rows = topo.rows;
        const last = rows.len - 1;
        const rim = topo.rim;
        const edges = topo.edges;
        const out: usize = @intFromBool(!hor);
        const in = out + 2;
        for (rs, nodes) |*r, *b| {
            const shrink = hor or rows[r.rank].items.len > 1 or b.w > ctx.cols;
            if (shrink and mode.fold()) {
                try foldMembers(a, b, mode == .methods, false);
                if (mode == .narrow) try foldMembers(a, b, false, true);
            }
            r.w = @max(r.w, if (shrink and mode.inset()) @max(5, b.w - 2) else b.w);
            r.h = @max(r.h, b.h);
        }
        const wires = try a.alloc(ClassWire, edges.len);
        for (wires, edges) |*w, e| {
            const l = &plan.links[e.id];
            w.* = .{ .link = l, .first = @intFromBool(l.ends[0] != e.from) };
        }
        const bands = try a.alloc(ClassBand, last + 1);
        @memset(bands, .{});
        const stride = try a.alloc([2]usize, nodes.len);
        @memset(stride, .{ 2, 2 });
        for (edges, wires, 0..) |e, *w, i| {
            const band = &bands[rs[e.from].rank];
            try band.edges.append(a, i);
            // A pair of tips must not hide the entire dotted or solid stroke.
            if (!hor and w.link.marks[0] != .none and w.link.marks[1] != .none) band.pad[0] = @max(2, band.pad[0]);
            // Keep the caption on the less crowded end, away from a shared hub.
            const left = rs[e.from].count[out];
            const right = rs[e.to].count[in];
            w.caption = @intFromBool(right < left or (left == right and w.link.marks[w.first] != .none));
            for ([_]usize{ e.from, e.to }, 0..) |id, side| {
                const card = width(w.link.card[w.first ^ side]);
                const text = width(w.label(side));
                if (card + text == 0) continue;
                const lines = @as(usize, @intFromBool(card > 0)) + @intFromBool(text > 0);
                band.pad[side] = @max(band.pad[side], if (hor) card + text + 2 * lines else lines);
                stride[id][side] = @max(stride[id][side], w.clearance(side, hor));
            }
        }

        // Reserve space for separate ports and their captions before alignment.
        var spacing: usize = if (hor or mode != .normal) 1 else 2;
        for (rs, stride) |*r, *step| {
            const size = if (hor) &r.h else &r.w;
            // Horizontal parents can line up with two three-row children.
            if (hor and snap and @max(r.count[out], r.count[in]) == 2) r.h = @max(r.h, 7);
            for ([_]usize{ out, in }, 0..) |d, side| {
                if (r.count[d] > 1) size.* = @max(size.*, (r.count[d] - 1) * step[side] + 3);
            }
            for ([_]usize{ out, in }, 0..) |d, side| {
                const n = r.count[d];
                if (n == 0) continue;
                const room = step[side];
                step[side] = @max(room, size.* / (n + 1));
                const margin = (size.* - (n - 1) * step[side] - 1) / 2;
                // Adjacent boxes each keep a corner between their ports.
                if (!hor and rows[r.rank].items.len > 1) spacing = @max(spacing, room -| (margin + 2));
            }
            const band = &bands[r.rank];
            band.depth = @max(band.depth, if (hor) r.w else r.h);
        }
        const cross = try a.alloc(usize, nodes.len);
        try route.relaxCrossPositions(a, edges, rs, rows, last, hor, spacing, cross);
        for (rs, cross) |*r, p| {
            if (hor) r.y = p else r.x = p;
        }
        // Visit neighbors in display order, not relation declaration order.
        for (rows) |row| for (row.items) |id| for (edges, wires) |e, *w| {
            if (e.from != id and e.to != id) continue;
            const side: usize = @intFromBool(e.from == id);
            const other = if (side == 0) e.from else e.to;
            const port = rs[other].port(if (side == 0) out else in, stride[other][side]);
            w.ports[side] = if (hor) port.y else port.x;
        };

        if (snap) for (bands) |band| straighten(band, wires, rs, hor);
        var along: usize = 0;
        var across: usize = 0;
        for (bands, rows, 0..) |band, row, rank| {
            for (row.items) |id| {
                const r = &rs[id];
                const pos = along + (band.depth - if (hor) r.w else r.h) / 2;
                if (hor) r.x = pos else r.y = pos;
                if (hor) r.y += band.shift else r.x += band.shift;
                across = @max(across, if (hor) r.y + r.h else r.x + r.w);
            }
            along += band.depth;
            if (rank == last) break;
            if (!hor and across > ctx.cols) return null;
            if (across > ctx.limits.max_cells) {
                ctx.work.stopped = .cells;
                return null;
            }
            along = try band.placeWires(a, wires, &bands[rank + 1], along, hor);
        }
        if (!hor) for (wires) |w| {
            for (w.ports, 0..) |p, side| {
                const text = @max(width(w.label(side)), width(w.link.card[w.first ^ side]));
                if (text > 0) across = @max(across, p + 2 + text);
            }
        };
        for (rs) |*r| {
            if (hor) r.y += rim[0] else r.x += rim[0];
        }
        across += rim[0] + rim[1];
        for (wires) |*w| {
            w.ports[0] += rim[0];
            w.ports[1] += rim[0];
        }
        const cols = if (hor) along else across;
        const height = if (hor) across else along;
        const notes = plan.notes;
        if (@max(cols, notes[0]) > ctx.cols) return null;
        if (height + notes[1] > ctx.rows) {
            ctx.work.height_rejected = true;
            return null;
        }
        if (height + notes[1] > ctx.limits.max_cells / @max(cols, notes[0])) {
            ctx.work.stopped = .cells;
            return null;
        }
        var g = try Grid.init(ctx, cols, height);
        for (nodes, rs) |b, r| {
            const extra = r.h - b.h;
            b.draw(ctx, &g, r.x, r.y, r.w, .{ .top = extra / 2, .bottom = extra - extra / 2, .highlight_name = true });
        }
        for (wires) |w| w.draw(&g, rs, hor);
        for (wires) |w| if (w.ports[0] != w.ports[1]) {
            g.owner = w.link.element;
            paths.rail(&g, !hor, w.lane, w.ports, w.link.stroke(!hor));
        };
        for (topo.arcs) |arc| if (!arc.draw(&g, rs, hor)) return null;
        if (g.overflow) return null;
        return .{ .grid = g, .score = Score.measure(g, topo.arcs) };
    }
};

const Candidate = struct { grid: Grid, score: Score };

const Score = struct {
    crossings: usize = 0,
    structural_detours: usize = 0,
    bends: usize = 0,
    ink: usize = 0,
    area: usize,

    fn measure(g: Grid, arcs: []const Arc) Score {
        var score = Score{ .area = g.w * g.h };
        // Prefer a dependency on the rim over breaking the ownership or
        // inheritance chain. Bidirectional links also read best face to face.
        for (arcs) |arc| {
            const m = arc.link.marks;
            if ((m[0] != .none and m[1] != .none) or
                (m[0] != .none and m[0] != .arrow) or
                (m[1] != .none and m[1] != .arrow)) score.structural_detours += 1;
        }
        for (g.cells) |cell| {
            if (cell.role != .edge) continue;
            score.ink += 1;
            if (cell.stroke.isCrossing()) score.crossings += 1;
            if (cell.stroke.isBend()) score.bends += 1;
        }
        return score;
    }
    fn better(s: Score, other: Score) bool {
        inline for (.{ "crossings", "structural_detours", "bends", "ink", "area" }) |key| {
            if (@field(s, key) != @field(other, key)) return @field(s, key) < @field(other, key);
        }
        return false;
    }
};

pub fn render(ctx: *c.Ctx, nodes: []const Box, links: []const Link, hor: bool, rev: bool, notes: [2]usize) c.Err!?Grid {
    var scratch = std.heap.ArenaAllocator.init(ctx.scratch);
    defer scratch.deinit();
    const a = scratch.allocator();
    const edges = try a.alloc(route.Edge, links.len);
    const counts = try a.alloc([2]usize, nodes.len);
    @memset(counts, .{ 0, 0 });
    var directed = false;
    var needs_ranks = links.len >= nodes.len;
    for (links, edges, 0..) |l, *e, i| {
        if (l.marks[0] == .triangle and l.marks[1] == .triangle) return null;
        directed = directed or l.marks[0] != .none or l.marks[1] != .none;
        const first = parentEnd(l);
        // A chain in declaration order need not be a chain in parent order.
        if (first == 1 or (l.marks[0] == .arrow and l.marks[1] == .arrow)) needs_ranks = true;
        e.* = .{ .from = l.ends[first], .to = l.ends[1 - first], .id = i };
        // Parallel relationships need separate rails on the same side.
        for (edges[0..i]) |prev| {
            if (prev.from == e.from and prev.to == e.to) return null;
        }
        if (e.from == e.to) continue;
        counts[e.from][0] += 1;
        counts[e.to][1] += 1;
        if (counts[e.from][0] > 1 or counts[e.to][1] > 1) needs_ranks = true;
    }
    if (!directed or !needs_ranks) return null;
    const plan = Plan{ .boxes = nodes, .links = links, .edges = edges, .hor = hor, .rev = rev, .notes = notes };
    const primary = try Topology.init(a, plan, false, null);
    const secondary = if (links.len >= nodes.len) try Topology.init(a, plan, true, primary) else null;
    if (primary == null and secondary == null) return null;
    var has_members = false;
    for (nodes) |node| {
        if (node.fields.len + node.methods.len != 0) has_members = true;
    }
    var arena = std.heap.ArenaAllocator.init(ctx.scratch);
    defer arena.deinit();
    var temp = ctx.*;
    temp.a = arena.allocator();
    // Prefer legible, unwrapped members. Within a width tier compare the
    // actual wires, not just bounding boxes or the ranker's estimates.
    var attempted = false;
    for ([_]Mode{ .normal, .tight, .slim, .methods, .wrap, .compact, .narrow }) |mode| {
        if ((hor and mode == .tight) or (!has_members and mode.fold())) continue;
        _ = arena.reset(.retain_capacity);
        var best: ?Candidate = null;
        choose: for ([_]?Topology{ primary, secondary }) |choice| {
            const topo = choice orelse continue;
            for ([_]bool{ true, false }) |snap| {
                if (attempted) try ctx.work.candidate();
                attempted = true;
                const candidate = try plan.attempt(&temp, topo, mode, snap) orelse continue;
                if (best == null or candidate.score.better(best.?.score)) best = candidate;
                if (candidate.score.crossings == 0 and candidate.score.bends == 0) break :choose;
            }
        }
        if (best) |result| {
            const g = result.grid;
            return .{ .w = g.w, .h = g.h, .cells = try ctx.a.dupe(c.Cell, g.cells) };
        }
    }
    return null;
}
