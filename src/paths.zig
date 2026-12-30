//! Shared path geometry. Keep ownership and direction until final rasterization.
const std = @import("std");
const c = @import("common.zig");
const Grid = c.Grid;
const Str = c.Str;

pub const Segment = struct {
    hor: bool,
    fixed: usize,
    lo: usize,
    hi: usize,
};

/// Record maximal straight runs during backtracking, independent of traversal order.
pub const Runs = struct {
    list: c.List(Segment) = .empty,

    pub fn add(self: *Runs, a: c.Alloc, w: usize, at: usize, hor: bool) !void {
        const fixed = if (hor) at / w else at % w;
        const coord = if (hor) at % w else at / w;
        if (self.list.items.len != 0) {
            const prev = &self.list.items[self.list.items.len - 1];
            if (prev.hor == hor and prev.fixed == fixed and (coord + 1 == prev.lo or coord == prev.hi + 1)) {
                prev.lo = @min(prev.lo, coord);
                prev.hi = @max(prev.hi, coord);
                return;
            }
        }
        try self.list.append(a, .{ .hor = hor, .fixed = fixed, .lo = coord, .hi = coord });
    }
};

fn blank(g: Grid, x: usize, y: usize, w: usize) bool {
    if (y >= g.h or x + w > g.w) return false;
    for (x -| 1..@min(g.w, x + w + 1)) |i| if (g.at(i, y).role != .none) return false;
    return true;
}

pub fn embed(g: *Grid, x: usize, y: usize, text: Str, tw: usize, style: ?u32) bool {
    if (y >= g.h or x + tw + 2 > g.w) return false;
    for (x..x + tw + 2) |i| {
        const cell = g.at(i, y);
        if (cell.role != .edge or !cell.stroke.isHorizontal()) return false;
    }
    // A caption interrupts the visible stroke, not the routed segment.
    g.at(x, y).* = .{ .owners = .{ .first = g.owner } };
    g.caption(x + 1, y, text, style);
    g.at(x + tw + 1, y).* = .{ .owners = .{ .first = g.owner } };
    for (x..x + tw + 2) |i| g.at(i, y).stroke = .under_label;
    return true;
}

pub const max_inline_width = 24;
// One space and at least one visible stroke on each side of the caption.
pub const embed_padding = 4;

pub fn inlineWidth(label: Str) usize {
    const w = c.width(label);
    return if (w <= max_inline_width) w else 0;
}

fn rightOf(g: *Grid, x: usize, y: usize, edge: anytype, tw: usize) bool {
    if (x + 1 + tw > g.w or y >= g.h) return false;
    for (x + 1..@min(x + tw + 2, g.w)) |i| if (g.at(i, y).role != .none) return false;
    g.caption(x + 1, y, edge.label, edge.style);
    return true;
}

/// At a vertical port the endpoint identifies the owner on either side.
/// Leave a clear cell between the caption and any neighboring wire.
pub fn besidePort(g: *Grid, x: usize, y: usize, edge: anytype) bool {
    return besideWithin(g, x, y, edge, inlineWidth(edge.label), 0, g.w);
}

pub fn besideWithin(g: *Grid, x: usize, y: usize, edge: anytype, tw: usize, left: usize, right: usize) bool {
    if (tw == 0) return false;
    if (x + 1 + tw <= right and rightOf(g, x, y, edge, tw)) return true;
    if (x < left + tw or y >= g.h) return false;
    for (x - tw -| 1..x) |i| if (g.at(i, y).role != .none) return false;
    g.caption(x - tw, y, edge.label, edge.style);
    return true;
}

/// A later route may have crossed or joined a previously recorded run.
/// Only the exclusive portion of a path can carry its caption.
pub fn place(g: *Grid, wires: anytype, stride: usize, segs: []const Segment, edge: anytype) bool {
    const text = edge.label;
    const style = edge.style;
    // The width cap limits reserved space, not a horizontal run that
    // already has room for the whole label.
    const tw = c.width(text);
    if (tw == 0) return false;
    var best: [2]?Segment = .{ null, null };
    for (segs) |seg| {
        var start = seg.lo;
        for (seg.lo..seg.hi + 2) |i| {
            if (i <= seg.hi) {
                const at = if (seg.hor) seg.fixed * stride + i else i * stride + seg.fixed;
                if (wires[at].owner == edge.element) continue;
            }
            const slot = &best[@intFromBool(!seg.hor)];
            if (start < i and (slot.* == null or i - start > slot.*.?.hi - slot.*.?.lo + 1))
                slot.* = .{ .hor = seg.hor, .fixed = seg.fixed, .lo = start, .hi = i - 1 };
            start = i + 1;
        }
    }
    if (best[0]) |seg| {
        const len = seg.hi - seg.lo + 1;
        if (len >= tw + embed_padding) {
            var x = seg.lo + (len - tw - 2) / 2;
            if (x == seg.lo + 1 and !g.at(seg.lo, seg.fixed).stroke.isHorizontal() and x + tw + 2 < seg.hi) x += 1;
            if (embed(g, x, seg.fixed, text, tw, style)) return true;
        }
    }
    if (tw > max_inline_width) return false;
    if (best[0]) |seg| {
        const x = (seg.lo + seg.hi + 1) / 2 -| tw / 2;
        for ([_]usize{ seg.fixed -% 1, seg.fixed + 1 }) |y| {
            if (!blank(g.*, x, y, tw)) continue;
            g.caption(x, y, text, style);
            return true;
        }
    }
    if (best[1]) |seg| return rightOf(g, seg.fixed, (seg.lo + seg.hi) / 2, edge, tw);
    return false;
}

/// Resolve legends after routing: a filtered or reordered slice must not change
/// the edge number. Keep the existing scoped and ordinary text/span formats.
pub const Legends = struct {
    const Row = struct {
        element: c.Id,
        left: Str,
        symbol: Str,
        right: Str,
        label: Str,
        style: ?u32,
        scoped: bool,
    };
    rows: c.List(Row) = .empty,
    widest: usize = 0,

    fn endpoint(a: c.Alloc, nodes: anytype, idx: usize, comptime field: Str) !Str {
        const n = nodes[idx];
        const name = try c.singleLine(a, @field(n, field));
        for (nodes, 0..) |other, i| {
            if (i != idx and c.eq(name, try c.singleLine(a, @field(other, field))))
                return c.fmt(a, "{s} [{s}]", .{ name, n.id });
        }
        return name;
    }

    pub fn add(self: *Legends, a: c.Alloc, edge: anytype, nodes: anytype, ends: [2]usize, comptime scoped: bool) !void {
        if (edge.label.len == 0) return;
        const field = if (scoped) "title" else "name";
        const from = try endpoint(a, nodes, ends[0], field);
        const to = try endpoint(a, nodes, ends[1], field);
        const symbol: Str = if (edge.tail == .none and edge.head == .arrow)
            (if (scoped) ">" else "→")
        else if (edge.tail == .arrow and edge.head == .arrow)
            "↔"
        else
            try c.fmt(a, "{s}─{s}", .{ edge.tail.tip(2) orelse "", edge.head.tip(0) orelse "" });
        const left = try c.fmt(a, "{d}. {s}", .{ edge.id + 1, from });
        const right = try c.fmt(a, "{s}: ", .{to});
        self.widest = @max(self.widest, c.width(left) + 2 + c.width(symbol) + c.width(right) + c.width(edge.label));
        try self.rows.append(a, .{ .element = edge.element, .left = left, .symbol = symbol, .right = right, .label = edge.label, .style = edge.style, .scoped = scoped });
    }

    pub fn finish(self: Legends, ctx: *c.Ctx, art: Grid) !Grid {
        const w = @max(art.w, self.widest);
        if (w > ctx.cols) return error.TooWide;
        if (self.rows.items.len == 0) return art;
        var out = try Grid.init(ctx, w, art.h + self.rows.items.len);
        out.blit(0, 0, art);
        for (self.rows.items, art.h..) |row, y| {
            out.owner = row.element;
            const x = c.width(row.left) + 1;
            const right = x + c.width(row.symbol) + 1;
            out.write(0, y, row.left, .text);
            if (row.scoped) {
                out.put(x - 1, y, " ", .text);
                out.put(right - 1, y, " ", .text);
            }
            out.write(x, y, row.symbol, if (row.scoped) .text else .edge);
            // An edge sample in the key is not part of the actual path.
            if (!row.scoped) for (x..right - 1) |i| {
                const cell = out.at(i, y);
                if (cell.stroke != .literal) cell.literal = cell.stroke.glyph();
                cell.stroke = .legend;
            };
            out.write(right, y, row.right, .text);
            out.caption(right + c.width(row.right), y, row.label, row.style);
        }
        return out;
    }
};

/// A bus candidate is disposable. Never erase an earlier bend, label, gate or tip.
/// ╪ is a straight-through crossing, unlike the shared junction ┼.
pub const Returns = struct {
    grid: *Grid,
    conflict: bool = false,

    pub fn put(self: *Returns, x: usize, y: usize, bytes: Str, role: c.Role) void {
        const g = self.grid;
        if (x >= g.w or y >= g.h) {
            self.conflict = true;
            return;
        }
        const cell = g.at(x, y);
        if (role == .border) {
            if (cell.role != .border) {
                self.conflict = true;
                return;
            }
        } else if (cell.role != .none) {
            const old = cell.stroke;
            const incoming = @import("stroke.zig").Stroke.of(bytes);
            if (cell.role == .edge) {
                if ((old.isHorizontal() and incoming.isVertical()) or (old.isVertical() and incoming.isHorizontal())) {
                    cell.owners.second = g.owner;
                    cell.set("╪", .edge);
                    return;
                }
                if (((old == .south_west or old == .heavy_sw) and incoming == .south) or
                    ((old == .north_west or old == .heavy_nw) and (incoming == .north or incoming == .west)) or
                    ((old == .east_north or old == .heavy_en) and incoming == .east))
                {
                    cell.set(bytes, .edge);
                    return;
                }
            }
            self.conflict = true;
            return;
        }
        g.put(x, y, bytes, role);
    }
};

/// Each state/class/ER relation owns an exclusive track. Paint between its
/// elbows after all perpendicular stubs, so an occupied cell is a crossing,
/// never a junction. No scan of unrelated relations is necessary.
pub fn rail(g: *Grid, hor: bool, fixed: usize, ports: [2]usize, stroke: Str) void {
    const lo = @min(ports[0], ports[1]);
    const hi = @max(ports[0], ports[1]);
    for (lo + 1..hi) |v| {
        const x = if (hor) v else fixed;
        const y = if (hor) fixed else v;
        g.put(x, y, if (g.at(x, y).role == .edge) "╪" else stroke, .edge);
    }
}

/// Projection onto the axis perpendicular to travel through a two-layer corridor.
pub const Track = struct {
    a: usize,
    b: usize,
    slot: usize = 0,

    fn lo(t: Track) usize {
        return @min(t.a, t.b);
    }
    fn hi(t: Track) usize {
        return @max(t.a, t.b);
    }
    fn less(tracks: []const Track, i: usize, j: usize) bool {
        const p = tracks[i];
        const q = tracks[j];
        return p.lo() < q.lo() or (p.lo() == q.lo() and p.a < q.a);
    }
    fn contains(t: Track, point: usize) i32 {
        return @intFromBool(t.lo() < point and point < t.hi());
    }
    // Crossings if p's lane precedes q's lane in the direction of travel.
    fn cost(p: Track, q: Track) i32 {
        return q.contains(p.b) + p.contains(q.a);
    }
};

/// Interval coloring is optional: it reduces width, but may increase crossings.
/// Insert each lane at the position with the lowest incremental crossing count.
pub fn schedule(a: c.Alloc, tracks: []Track, pack: bool) !usize {
    const indices = try a.alloc(usize, tracks.len);
    for (indices, 0..) |*v, i| v.* = i;
    std.mem.sort(usize, indices, @as([]const Track, tracks), Track.less);
    // Non-overlapping tracks may share a lane only in packed mode. A
    // dedicated lane otherwise borrows its single index from the sorted list.
    const lanes = try a.alloc([]const usize, tracks.len);
    var n: usize = 0;
    if (pack) {
        const groups = try a.alloc(c.List(usize), tracks.len);
        @memset(groups, .empty);
        for (indices) |i| {
            var k: usize = 0;
            while (k < n and tracks[groups[k].getLast()].hi() + 1 >= tracks[i].lo()) k += 1;
            if (k == n) n += 1;
            try groups[k].append(a, i);
        }
        for (0..n) |i| lanes[i] = groups[i].items;
    } else {
        n = tracks.len;
        for (lanes, 0..) |*lane, i| lane.* = indices[i..][0..1];
    }
    const order = try a.alloc(usize, n);
    for (0..n) |j| {
        var at: usize = 0;
        var best: i64 = 0;
        var delta: i64 = 0;
        for (order[0..j], 0..) |old, k| {
            for (lanes[old]) |p| for (lanes[j]) |q| {
                delta += tracks[p].cost(tracks[q]) - tracks[q].cost(tracks[p]);
            };
            if (delta < best) {
                best = delta;
                at = k + 1;
            }
        }
        std.mem.copyBackwards(usize, order[at + 1 .. j + 1], order[at..j]);
        order[at] = j;
    }
    for (order, 0..) |id, slot| for (lanes[id]) |i| {
        tracks[i].slot = slot;
    };
    return n;
}

fn edgeEnds(e: anytype) [2]usize {
    if (@hasField(@TypeOf(e), "ends")) return e.ends;
    return .{ e.from, e.to };
}

/// Detect whether `edges` form a single directed chain spanning all `order.len` nodes.
pub fn topoChain(a: c.Alloc, edges: anytype, order: []usize) !bool {
    if (edges.len + 1 != order.len) return false;
    const incoming = try a.alloc(bool, order.len);
    @memset(incoming, false);
    const next = try a.alloc(?usize, order.len);
    @memset(next, null);
    for (edges) |e| {
        const u, const v = edgeEnds(e);
        if (incoming[v] or next[u] != null) return false;
        incoming[v] = true;
        next[u] = v;
    }
    order[0] = std.mem.findScalar(bool, incoming, false) orelse return false;
    for (1..order.len) |i| order[i] = next[order[i - 1]] orelse return false;
    return next[order[order.len - 1]] == null;
}

fn visitBackEdges(edges: anytype, colors: []u8, back: []bool, i: usize) void {
    colors[i] = 1;
    for (edges, 0..) |e, j| {
        const u, const v = edgeEnds(e);
        if (u == i) {
            if (colors[v] == 0) {
                visitBackEdges(edges, colors, back, v);
            } else if (colors[v] == 1) {
                back[j] = true;
            }
        }
    }
    colors[i] = 2;
}

/// Break directed cycles with DFS and assign longest-path ranks via Kahn's algorithm.
pub fn assignRanks(a: c.Alloc, edges: anytype, ranks: []usize, prefer_sources: bool) !usize {
    const n = ranks.len;
    @memset(ranks, 0);
    const colors = try a.alloc(u8, n);
    @memset(colors, 0);
    const back = try a.alloc(bool, edges.len);
    @memset(back, false);
    const pending = try a.alloc(usize, n);
    @memset(pending, 0);
    if (prefer_sources) {
        const raw_in = try a.alloc(usize, n);
        @memset(raw_in, 0);
        for (edges) |e| raw_in[edgeEnds(e)[1]] += 1;
        for (0..n) |i| if (raw_in[i] == 0 and colors[i] == 0) {
            visitBackEdges(edges, colors, back, i);
        };
    }
    for (0..n) |i| if (colors[i] == 0) {
        visitBackEdges(edges, colors, back, i);
    };
    for (edges, 0..) |e, j| if (!back[j]) {
        pending[edgeEnds(e)[1]] += 1;
    };
    const done = std.math.maxInt(usize);
    var max_rank: usize = 0;
    for (0..n) |_| {
        const i = std.mem.findScalar(usize, pending, 0) orelse break;
        pending[i] = done;
        for (edges, 0..) |e, j| if (!back[j]) {
            const u, const v = edgeEnds(e);
            if (u == i) {
                pending[v] -= 1;
                ranks[v] = @max(ranks[v], ranks[i] + 1);
                max_rank = @max(max_rank, ranks[v]);
            }
        };
    }
    return max_rank;
}

/// Circular 16-bucket Dial priority queue for bounded non-negative edge costs (< 16).
pub const DialQueue = struct {
    pub const bucket_count: usize = 16;
    buckets: *[bucket_count]c.List(u32),
    work: *c.Work,
    active: usize = 0,
    cur_cost: u32 = 0,

    pub fn reset(self: *DialQueue) void {
        for (self.buckets) |*b| b.clearRetainingCapacity();
        self.active = 0;
        self.cur_cost = 0;
    }

    pub fn push(self: *DialQueue, a: c.Alloc, cost: u32, state: u32) !void {
        try self.buckets[cost % bucket_count].append(a, state);
        self.active += 1;
    }

    pub fn pop(self: *DialQueue) c.Err!?u32 {
        if (self.active == 0) return null;
        try self.work.step();
        while (self.buckets[self.cur_cost % bucket_count].items.len == 0) self.cur_cost += 1;
        self.active -= 1;
        return self.buckets[self.cur_cost % bucket_count].pop().?;
    }
};
