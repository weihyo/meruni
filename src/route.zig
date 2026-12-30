//! Orthogonal Sugiyama rank layout with barycenter ordering, cross-axis
//! alignment, per-rank compact gaps, bend-minimizing routing, inline edge
//! labels, and guaranteed fallback to multi-port channel routing.
const std = @import("std");
const c = @import("common.zig");
const paths = @import("paths.zig");
const lanes = @import("flow_lanes.zig");
const Str = c.Str;
const Grid = c.Grid;
const Alloc = c.Alloc;

pub const Dir = enum(u2) {
    lr,
    td,
    rl,
    bt,
    pub fn parse(s: Str) !Dir {
        if (c.eq(s, "LR")) return .lr;
        if (c.eq(s, "TD") or c.eq(s, "TB") or s.len == 0) return .td;
        if (c.eq(s, "RL")) return .rl;
        if (c.eq(s, "BT")) return .bt;
        return c.bad;
    }
};

pub const Node = struct {
    element: c.Id = .none,
    id: Str,
    name: Str,
    note: Str = "",
    shape: c.Shape = .rect,
    inner: ?Grid = null,
    explicit: bool = false,
    declared: bool = false,
    order: usize = 0,
};

pub const Head = enum {
    none,
    arrow,
    circle,
    cross,
    pub fn oriented(self: Head, d: usize) ?Tip {
        return switch (self) {
            .none => null,
            .arrow => @fromBackingInt(@intCast(d)),
            .circle => .circle,
            .cross => .cross,
        };
    }
    pub fn tip(self: Head, d: usize) ?Str {
        const symbol = self.oriented(d) orelse return null;
        return symbol.glyph();
    }
};

const Tip = enum {
    right,
    down,
    left,
    up,
    circle,
    cross,

    fn glyph(self: Tip) Str {
        return ([_]Str{ "▶", "▼", "◄", "▲", "o", "×" })[@backingInt(self)];
    }
};

pub const Line = enum { solid, dotted, thick, invisible };
pub const Scope = struct { element: c.Id = .none, parent: usize = 0, dir: Dir, id: Str = "", title: Str = "", order: usize = 0, graph: Graph = .{} };

pub const Edge = struct {
    element: c.Id = .none,
    id: usize = 0,
    external: Str = "",
    style: ?u32 = null,
    order: usize = 0,
    from: usize,
    to: usize,
    label: Str = "",
    line: Line = .solid,
    tail: Head = .none,
    head: Head = .arrow,
    reversed: bool = false,
};

pub const Graph = struct {
    order: usize = 0,
    nodes: c.List(Node) = .empty,
    edges: c.List(Edge) = .empty,
    pub fn index(g: Graph, id: Str) ?usize {
        for (g.nodes.items, 0..) |n, i| if (c.eq(n.id, id)) return i;
        return null;
    }
    pub fn add(g: *Graph, a: Alloc, n: Node, max_nodes: usize) !usize {
        if (g.index(n.id)) |i| {
            if (n.explicit) {
                const prev = g.nodes.items[i];
                if (prev.explicit and (!c.eq(prev.name, n.name) or prev.shape != n.shape)) return c.bad;
                g.nodes.items[i] = n;
                g.nodes.items[i].order = prev.order;
                g.nodes.items[i].declared = prev.declared or n.declared;
                if (prev.note.len > 0 and n.note.len == 0) g.nodes.items[i].note = prev.note;
            }
            return i;
        }
        if (g.nodes.items.len >= max_nodes) return error.LimitNodes;
        try g.nodes.append(a, n);
        g.nodes.items[g.nodes.items.len - 1].order = g.order;
        return g.nodes.items.len - 1;
    }
    pub fn link(g: *Graph, a: Alloc, e: Edge, max_edges: usize) !void {
        if (g.edges.items.len >= max_edges) return error.LimitEdges;
        try g.edges.append(a, e);
        g.edges.items[g.edges.items.len - 1].order = g.order;
    }
};

pub const Point = struct {
    x: usize,
    y: usize,
    pub fn moved(p: Point, d: usize) Point {
        return switch (d) {
            0 => .{ .x = p.x + 1, .y = p.y },
            1 => .{ .x = p.x, .y = p.y + 1 },
            2 => .{ .x = p.x -% 1, .y = p.y },
            else => .{ .x = p.x, .y = p.y -% 1 },
        };
    }
    pub fn across(p: Point, hor: bool) usize {
        return if (hor) p.y else p.x;
    }
};

pub const Rect = struct {
    x: usize = 0,
    y: usize = 0,
    w: usize = 0,
    h: usize = 0,
    rank: usize = 0,
    count: [4]usize = @splat(0),
    used: [4]usize = @splat(0),
    pub fn along(r: Rect, hor: bool) usize {
        return if (hor) r.w else r.h;
    }
    pub fn across(r: Rect, hor: bool) usize {
        return if (hor) r.h else r.w;
    }
    pub fn portStride(r: Rect, hor: bool, count: usize, guided: bool) usize {
        const len = r.across(hor);
        const min_step: usize = if (guided and len >= 2 * count + 1) 2 else 1;
        return @max(len / (count + 1), min_step);
    }
    pub fn port(r: *Rect, d: usize, stride: usize) Point {
        const idx = r.used[d] * stride;
        r.used[d] += 1;
        const n = (r.count[d] - 1) * stride + 1;
        if (d % 2 == 0) return .{ .x = if (d == 0) r.x + r.w - 1 else r.x, .y = r.y + (r.h - n) / 2 + idx };
        return .{ .x = r.x + (r.w - n) / 2 + idx, .y = if (d == 1) r.y + r.h - 1 else r.y };
    }
    fn centerCross(r: Rect, hor: bool) usize {
        return if (hor) r.y + (r.h - 1) / 2 else r.x + (r.w - 1) / 2;
    }
};

fn rank(a: Alloc, edges: []const Edge, rs: []Rect) !usize {
    const ranks = try a.alloc(usize, rs.len);
    const max = try paths.assignRanks(a, edges, ranks, true);
    for (rs, ranks) |*r, rk| r.rank = rk;
    return max;
}

fn countCrossings(edges: []const Edge, rs: []const Rect, pos_in_rank: []const usize) usize {
    var total: usize = 0;
    for (edges, 0..) |e1, i| {
        const r1 = rs[e1.from].rank;
        if (rs[e1.to].rank != r1 + 1) continue;
        for (edges[i + 1 ..]) |e2| {
            if (rs[e2.from].rank != r1 or rs[e2.to].rank != r1 + 1) continue;
            const a1 = pos_in_rank[e1.from];
            const b1 = pos_in_rank[e1.to];
            const a2 = pos_in_rank[e2.from];
            const b2 = pos_in_rank[e2.to];
            if ((a1 < a2 and b1 > b2) or (a1 > a2 and b1 < b2)) total += 1;
        }
    }
    return total;
}

pub fn orderRanks(a: Alloc, edges: []const Edge, rs: []const Rect, last: usize) ![]c.List(usize) {
    const by_rank = try a.alloc(c.List(usize), last + 1);
    @memset(by_rank, .empty);
    for (0..rs.len) |i| try by_rank[rs[i].rank].append(a, i);
    if (last == 0 or edges.len < 2) return by_rank;

    const pos_in_rank = try a.alloc(usize, rs.len);
    const sums = try a.alloc(usize, rs.len);
    const cnts = try a.alloc(usize, rs.len);
    const snapshot = try a.alloc(usize, rs.len);

    for (0..last + 1) |rk| {
        for (by_rank[rk].items, 0..) |nid, idx| pos_in_rank[nid] = idx;
    }
    var best_cross = countCrossings(edges, rs, pos_in_rank);
    if (best_cross == 0) return by_rank;

    for (0..4) |pass| {
        var r: usize = 0;
        while (r <= last) : (r += 1) {
            const rk = if (pass % 2 == 0) r else last - r;
            const row = by_rank[rk].items;
            if (row.len <= 1) continue;
            @memcpy(snapshot[0..row.len], row);
            @memset(sums, 0);
            @memset(cnts, 0);
            for (edges) |e| {
                if (pass % 2 == 0 and rs[e.to].rank == rk and rk > 0 and rs[e.from].rank + 1 == rk) {
                    sums[e.to] += pos_in_rank[e.from] * 100;
                    cnts[e.to] += 1;
                } else if (pass % 2 == 1 and rs[e.from].rank == rk and rs[e.to].rank == rk + 1) {
                    sums[e.from] += pos_in_rank[e.to] * 100;
                    cnts[e.from] += 1;
                }
            }
            // Stable insertion sort by barycenter.
            for (1..row.len) |i| {
                const key = row[i];
                if (cnts[key] == 0) continue;
                const kv = sums[key] / cnts[key];
                var j = i;
                while (j > 0) : (j -= 1) {
                    const prev = row[j - 1];
                    if (cnts[prev] == 0 or sums[prev] / cnts[prev] <= kv) break;
                    row[j] = prev;
                }
                row[j] = key;
            }
            for (row, 0..) |nid, idx| pos_in_rank[nid] = idx;
            const cur_cross = countCrossings(edges, rs, pos_in_rank);
            if (cur_cross <= best_cross) {
                best_cross = cur_cross;
            } else {
                @memcpy(row, snapshot[0..row.len]);
                for (row, 0..) |nid, idx| pos_in_rank[nid] = idx;
            }
        }
        if (best_cross == 0) break;
    }
    return by_rank;
}

const Seg = paths.Segment;

pub const Port = struct {
    d: usize = 0,
    d_out: usize = 0,
    d_in: usize = 0,
    a: Point = undefined,
    b: Point = undefined,
    start: Point = undefined,
    end: Point = undefined,
    dist: usize = 0,
    track: usize = 0,
    segs: []Seg = &.{},
    merge_stem: ?Point = null,
};

pub const Wire = struct {
    participants: c.Owners = .{},
    mask: u8 = 0,
    line: Line = .solid,
    tip: ?Tip = null,
    joined: bool = false,
    owner: c.Id = .none,
    style: ?u32 = null,
    pub fn glyph(w: Wire) Str {
        if (w.tip) |s| return s.glyph();
        const thick = w.line == .thick;
        return switch (w.mask) {
            5 => switch (w.line) {
                .solid => "─",
                .thick => "━",
                .dotted => "╌",
                .invisible => " ",
            },
            10 => switch (w.line) {
                .solid => "│",
                .thick => "┃",
                .dotted => "╎",
                .invisible => " ",
            },
            3 => if (thick) "┏" else "┌",
            6 => if (thick) "┓" else "┐",
            9 => if (thick) "┗" else "└",
            12 => if (thick) "┛" else "┘",
            7 => "┬",
            13 => "┴",
            11 => "├",
            14 => "┤",
            else => if (w.joined) "┼" else "╪",
        };
    }
    pub fn add(w: *Wire, a: Alloc, in: usize, out: usize, edge: Edge) !void {
        // Caption eligibility and style are exclusive, hit ownership is not.
        try w.participants.add(a, edge.element);
        w.owner = if (w.mask == 0) edge.element else .none;
        w.style = if (w.mask == 0) edge.style else null;
        w.mask |= (@as(u8, 1) << @intCast(in)) | (@as(u8, 1) << @intCast(out));
        w.line = edge.line;
    }
};

const Bend = enum { early, middle, late };

const Router = struct {
    w: usize,
    h: usize,
    block: []bool,
    wires: []Wire,
    parent: []u32,
    dist: []u32,
    touched: c.List(u32) = .empty,
    queue: []u32,
    buckets: *[16]c.List(u32),
    work: *c.Work,

    fn init(a: Alloc, w: usize, h: usize, ctx: *c.Ctx) !Router {
        const cells = try ctx.checkCells(w, h);
        if (cells > std.math.maxInt(u32) / 4) return c.limit;
        const states = cells * 4;
        const buckets = try a.create([16]c.List(u32));
        buckets.* = @splat(.empty);
        const block = try a.alloc(bool, w * h);
        @memset(block, false);
        const dist = try a.alloc(u32, states);
        @memset(dist, std.math.maxInt(u32));
        return .{
            .buckets = buckets,
            .work = ctx.work,
            .w = w,
            .h = h,
            .block = block,
            .wires = try a.alloc(Wire, w * h),
            .parent = try a.alloc(u32, states),
            .dist = dist,
            .queue = try a.alloc(u32, states),
        };
    }

    fn index(r: Router, p: Point) usize {
        return p.y * r.w + p.x;
    }

    fn inside(r: Router, p: Point) bool {
        return p.x < r.w and p.y < r.h;
    }

    fn recordBacktrack(r: Router, a: Alloc, end_state: usize, start_state: usize, enter_dir: usize, e: Edge, p: *Port) !void {
        var runs = paths.Runs{};
        var cur = end_state;
        var out = enter_dir;
        while (true) {
            const at = cur / 4;
            const prev_d = cur % 4;
            try r.wires[at].add(r.work.a, prev_d ^ 2, out, e);
            if (e.label.len != 0 and prev_d == out) try runs.add(a, r.w, at, out % 2 == 0);
            if (cur == start_state) break;
            out = prev_d;
            cur = r.parent[cur];
        }
        p.segs = runs.list.items;
        r.wires[end_state / 4].tip = e.head.oriented(enter_dir);
    }

    fn heuristic(w: usize, cell: usize, end_x: usize, end_y: usize) u32 {
        return @intCast(absDiff(cell % w, end_x) + absDiff(cell / w, end_y));
    }

    const Policy = union(enum) { forward: *const lanes.Lane, clear, crossing };

    // Bend-minimizing A* over 16-bucket Dial queue (0 <= delta_f <= 11 < 16).
    fn searchClean(r: *Router, a: Alloc, p: *Port, e: Edge, policy: Policy) !bool {
        const f_out = p.d_out;
        const f_enter = p.d_in ^ 2;
        const from = r.index(p.start);
        const to = r.index(p.end);
        const start = from * 4 + f_out;
        const inf = std.math.maxInt(u32);
        defer {
            for (r.touched.items) |st| r.dist[st] = inf;
            r.touched.clearRetainingCapacity();
        }
        const end_x = to % r.w;
        const end_y = to / r.w;
        const start_h = heuristic(r.w, from, end_x, end_y);
        var queue = paths.DialQueue{ .buckets = r.buckets, .work = r.work };
        queue.reset();
        queue.cur_cost = start_h;
        r.dist[start] = 0;
        try r.touched.append(a, @intCast(start));
        r.parent[start] = @intCast(start);
        try queue.push(a, start_h, @intCast(start));

        while (try queue.pop()) |popped| {
            const state: usize = popped;
            const cell = state / 4;
            const cur_g = r.dist[state];
            if (cur_g + heuristic(r.w, cell, end_x, end_y) < queue.cur_cost) continue;

            const prev = state % 4;
            if (cell == to) {
                try r.recordBacktrack(a, state, start, f_enter, e, p);
                return true;
            }
            const x = cell % r.w;
            const y = cell / r.w;
            const straight = cell == from or r.wires[cell].mask != 0;
            for ([_]usize{ prev, (prev + 1) % 4, (prev + 3) % 4 }) |dir| {
                if (straight and dir != prev) continue;
                const nxt_pt = (Point{ .x = x, .y = y }).moved(dir);
                if (!r.inside(nxt_pt)) continue;
                if (policy == .forward) {
                    if (dir == p.d_in) continue;
                    // Turns stay in their slots. Long edges follow the
                    // reserved lane between turns, also in reverse layouts.
                    const lane = policy.forward;
                    const hor = f_out % 2 == 0;
                    const pos = nxt_pt.across(!hor);
                    const out = absDiff(pos, p.start.across(!hor));
                    const into = absDiff(pos, p.end.across(!hor));
                    if (dir != f_out and out != lane.exit and into != lane.entry) continue;
                    if (lane.side != .local and nxt_pt.across(hor) != lane.cross and out > lane.exit and into > lane.entry) continue;
                }
                const at = r.index(nxt_pt);
                if (at == from) continue;
                if (at == to) {
                    if (dir != f_enter) continue;
                } else if (r.block[at]) continue;
                const perp: u8 = if (dir % 2 == 0) 10 else 5;
                if (r.wires[at].mask != 0 and (policy != .crossing or r.wires[at].mask != perp)) continue;
                var step_cost: u32 = if (dir == prev) 1 else 6;
                if (r.wires[at].mask != 0) step_cost += 4;
                const next = at * 4 + dir;
                const ng = cur_g + step_cost;
                if (ng < r.dist[next]) {
                    if (r.dist[next] == inf) try r.touched.append(a, @intCast(next));
                    r.dist[next] = ng;
                    r.parent[next] = @intCast(state);
                    try queue.push(a, ng + heuristic(r.w, at, end_x, end_y), @intCast(next));
                }
            }
        }
        return false;
    }

    // Original directed BFS fallback for dense/spread routing.
    fn search(r: Router, a: Alloc, p: *Port, e: Edge, cross: bool, bend: Bend) !bool {
        const f_out = p.d_out;
        const f_enter = p.d_in ^ 2;
        const from = r.index(p.start);
        const to = r.index(p.end);
        const start = from * 4 + f_out;
        const none = std.math.maxInt(u32);
        @memset(r.parent, none);
        r.parent[start] = @intCast(start);
        r.queue[0] = @intCast(start);
        var head: usize = 0;
        var tail: usize = 1;
        while (head < tail) : (head += 1) {
            try r.work.step();
            const state: usize = r.queue[head];
            const cell = state / 4;
            const prev = state % 4;
            if (cell == to) {
                try r.recordBacktrack(a, state, start, f_enter, e, p);
                return true;
            }
            const x = cell % r.w;
            const y = cell / r.w;
            const straight = cell == from or r.wires[cell].mask != 0;
            var order = [4]usize{ f_enter, (f_enter + 1) % 4, (f_enter + 3) % 4, f_enter ^ 2 };
            const mx = (p.start.x + p.end.x) / 2;
            const my = (p.start.y + p.end.y) / 2;
            const middle = switch (f_enter) {
                0 => x >= mx,
                1 => y >= my,
                2 => x <= mx,
                else => y <= my,
            };
            if (bend == .early or (bend == .middle and middle)) {
                const side: usize = if (f_enter % 2 == 0) (if (p.end.y < y) @as(usize, 3) else 1) else (if (p.end.x < x) @as(usize, 2) else 0);
                order = .{ side, f_enter, side ^ 2, f_enter ^ 2 };
            }
            for (order) |dir| {
                if (dir == (prev ^ 2) or (straight and dir != prev)) continue;
                const pos = (Point{ .x = x, .y = y }).moved(dir);
                if (!r.inside(pos)) continue;
                const at = r.index(pos);
                if (at == from) continue;
                if (at == to) {
                    if (dir != f_enter) continue;
                } else if (r.block[at]) continue;
                const perp: u8 = if (dir % 2 == 0) 10 else 5;
                if (r.wires[at].mask != 0 and (!cross or r.wires[at].mask != perp)) continue;
                const next = at * 4 + dir;
                if (r.parent[next] == none) {
                    r.parent[next] = @intCast(state);
                    r.queue[tail] = @intCast(next);
                    tail += 1;
                }
            }
        }
        return false;
    }

    const Branch = struct { index: usize, x: usize };

    // Follow the last elbow pair back from the arrow. A crossing, another
    // bend or a shared cell makes this tail ineligible for replacement.
    fn arrival(r: Router, p: Port, id: c.Id) ?usize {
        var at = p.end.moved(p.d_in);
        const elbow = r.wires[r.index(at)];
        if (elbow.owner != id) return null;
        if (elbow.mask != 10) {
            const forward: u8 = if (p.d == 1) 2 else 8;
            const left = elbow.mask == (forward | 4);
            if (!left and elbow.mask != (forward | 1)) return null;
            while (true) {
                at = at.moved(if (left) 2 else 0);
                if (!r.inside(at)) return null;
                const w = r.wires[r.index(at)];
                if (w.owner != id) return null;
                if (w.mask == 5) continue;
                const side: u8 = if (left) 1 else 4;
                if (w.mask != ((forward ^ 10) | side)) return null;
                break;
            }
        }
        at = at.moved(p.d_in);
        const stem = r.wires[r.index(at)];
        if (stem.owner != id or stem.mask != 10 or r.block[r.index(at)]) return null;
        return at.x;
    }

    // Reuse the independently routed stems. Validate the entire splice before
    // changing any wire so an obstructed bus leaves the original arrows intact.
    fn mergeIncoming(r: Router, rs: []const Rect, dst: usize, edges: []const Edge, ports: []Port, scratch: []Branch) !void {
        const center = rs[dst].centerCross(false);
        var lo = center;
        var hi = center;
        var n: usize = 0;
        var shortcut = false;
        var branching = false;
        for (edges, ports, 0..) |e, p, i| {
            if (e.to != dst) continue;
            if (e.tail != .none or e.head != .arrow) return;
            if (n > 0) {
                const first = edges[scratch[0].index];
                if (e.line != first.line or e.style != first.style) return;
            }
            // Keep parallel and many-to-many routes individually traceable.
            if (rs[e.from].count[p.d] > 1) {
                if (branching) return;
                branching = true;
            }
            if (rs[e.from].rank + 1 < rs[dst].rank) shortcut = true;
            const x = r.arrival(p, e.element) orelse return;
            lo = @min(lo, x);
            hi = @max(hi, x);
            scratch[n] = .{ .index = i, .x = x };
            n += 1;
        }
        if (!shortcut or n < 2) return;
        const group = scratch[0..n];
        const first = edges[group[0].index];
        const p0 = ports[group[0].index];
        const tip = Point{ .x = center, .y = p0.end.y };
        const trunk = tip.moved(p0.d_in);
        const join = trunk.moved(p0.d_in);
        const row = r.wires[join.y * r.w ..][0..r.w];
        // Each validated stem occupies one distinct cell. Anything else
        // on the new bus or the two-cell trunk must stay untouched.
        var occupied: usize = 0;
        for (lo..hi + 1) |x| {
            if (r.block[join.y * r.w + x]) return;
            if (row[x].mask != 0) occupied += 1;
        }
        if (occupied != n) return;
        for ([_]Point{ trunk, tip }) |at| {
            if (r.wires[r.index(at)].mask == 0 and !r.block[r.index(at)]) continue;
            for (group) |b| {
                const end = ports[b.index].end;
                if (center == end.x or (at.y == trunk.y and center >= @min(b.x, end.x) and center <= @max(b.x, end.x))) break;
            } else return;
        }

        const forward: u8 = if (p0.d == 1) 2 else 8;
        for (lo..hi + 1) |x| {
            var mask: u8 = if (row[x].mask != 0) forward ^ 10 else 0;
            if (x > lo) mask |= 4;
            if (x < hi) mask |= 1;
            if (x == center) mask |= forward;
            row[x] = .{ .mask = mask, .joined = true, .line = first.line, .style = first.style };
            for (group) |b| if (x >= @min(center, b.x) and x <= @max(center, b.x)) {
                try row[x].participants.add(r.work.a, edges[b.index].element);
            };
        }
        for (group) |b| {
            const p = &ports[b.index];
            const start = @min(b.x, p.end.x);
            const stop = @max(b.x, p.end.x);
            @memset(r.wires[trunk.y * r.w + start ..][0 .. stop - start + 1], .{});
            r.wires[r.index(p.end)] = .{};
            // Only the outer arms are exclusive. Move their caption runs
            // with them; shared cells have no owner and cannot take a label.
            if ((b.x == lo and stop <= center) or (b.x == hi and start >= center)) {
                for (p.segs) |*seg| {
                    if (!seg.hor or seg.fixed != trunk.y or seg.lo <= start or seg.hi >= stop) continue;
                    seg.fixed = join.y;
                    for (row[seg.lo .. seg.hi + 1]) |*cell| cell.owner = edges[b.index].element;
                }
            }
            const before = Point{ .x = b.x, .y = join.moved(p.d_in).y };
            const wire = r.wires[r.index(before)];
            p.merge_stem = if (wire.owner == edges[b.index].element and wire.mask == 10) before else p.start;
        }
        r.wires[r.index(trunk)] = .{ .participants = row[center].participants, .mask = 10, .line = first.line, .style = first.style };
        r.wires[r.index(tip)] = .{ .participants = row[center].participants, .mask = 10, .line = first.line, .style = first.style, .tip = first.head.oriented(p0.d) };
    }

    fn less(ports: []Port, a: usize, b: usize) bool {
        return ports[a].dist < ports[b].dist;
    }

    fn solve(r: *Router, a: Alloc, ports: []Port, edges: []const Edge, mode: Mode) !void {
        if (mode == .guided) {
            @memset(r.wires, .{});
            for (edges, ports, mode.guided.lanes) |e, *p, *lane| {
                if (!try r.searchClean(a, p, e, .{ .forward = lane })) return c.layout;
            }
            return;
        }
        const order = try a.alloc(usize, ports.len);
        for (0..ports.len) |i| order[i] = i;
        std.mem.sort(usize, order, ports, less);

        // First try bend-minimizing shortest paths in normal mode for crisp straight lines.
        if (mode == .normal) {
            for ([_]u8{ 1, 0 }) |seq| {
                if (seq == 0) try r.work.candidate();
                @memset(r.wires, .{});
                for (ports) |*p| p.segs = &.{};
                var ok = true;
                for (0..ports.len) |j| {
                    const i = if (seq == 0) j else order[j];
                    if (try r.searchClean(a, &ports[i], edges[i], .clear)) continue;
                    if (try r.searchClean(a, &ports[i], edges[i], .crossing)) continue;
                    ok = false;
                    break;
                }
                if (ok) return;
            }
        }

        const spread = mode == .spread;
        outer: for (0..4) |k| {
            if (k != 0 or mode == .normal) try r.work.candidate();
            @memset(r.wires, .{});
            for (ports) |*p| p.segs = &.{};
            const bend: Bend = if (spread) (if (k == 3) Bend.early else Bend.middle) else if (k == 0) .late else .early;
            const seq = if (spread) ([_]u8{ 0, 1, 2, 1 })[k] else ([_]u8{ 0, 0, 1, 2 })[k];
            for (0..ports.len) |j| {
                const i = switch (seq) {
                    0 => j,
                    1 => order[j],
                    else => order[ports.len - j - 1],
                };
                if (!spread and try r.search(a, &ports[i], edges[i], false, bend)) continue;
                if (!try r.search(a, &ports[i], edges[i], true, bend)) continue :outer;
            }
            return;
        }
        return c.layout;
    }
};

const Mode = union(enum) { normal, spread, channel, guided: *const lanes.Plan };

// Scheduled channels have no undecided cells: the two ranks use opposite
// port parity, and overlapping tracks have already been given separate
// lanes. Deposit their three segments directly into the occupancy grid.
// A search matrix would duplicate both the grid and its ownership data.
const Channel = struct {
    const Stroke = @import("stroke.zig").Stroke;
    grid: *Grid,
    hor: bool,
    gates: bool,

    fn at(self: Channel, along: usize, across: usize) *c.Cell {
        return if (self.hor) self.grid.at(along, across) else self.grid.at(across, along);
    }

    fn segment(self: Channel, e: Edge, major: bool, fixed: usize, lo: usize, hi: usize) !void {
        const horizontal = self.hor == major;
        const stroke: Stroke = switch (e.line) {
            .solid => if (horizontal) .horizontal else .vertical,
            .thick => if (horizontal) .heavy_x else .heavy_y,
            .dotted => if (horizontal) .dash_x else .dash_y,
            .invisible => unreachable,
        };
        for (lo..hi) |i| {
            const cell = if (major) self.at(i, fixed) else self.at(fixed, i);
            switch (cell.role) {
                .none => {
                    cell.stroke = stroke;
                    cell.role = .edge;
                    cell.literal = "";
                    cell.style_idx = e.style orelse c.Cell.no_style;
                    cell.owners.first = e.element;
                },
                .edge => {
                    if (!(if (horizontal) cell.stroke.isVertical() else cell.stroke.isHorizontal())) return c.layout;
                    cell.stroke = .crossing;
                    cell.style_idx = c.Cell.no_style;
                    cell.owners.second = e.element;
                },
                .border => {
                    if (!major or !self.gates) return c.layout;
                    cell.stroke = .crossing;
                    cell.owners = .{ .first = e.element };
                },
                else => return c.layout,
            }
        }
    }

    fn stub(self: Channel, edge: Edge, cross: usize, port: usize, lane: usize) !void {
        if (port < lane) return self.segment(edge, true, cross, port, lane);
        return self.segment(edge, true, cross, lane + 1, port + 1);
    }

    fn draw(self: Channel, ports: []const Port, edges: []const Edge, base: usize, work: *c.Work) !void {
        for (ports, edges) |p, e| {
            try work.check();
            const lane = base + p.track + 1;
            const from = p.start.across(self.hor);
            const to = p.end.across(self.hor);
            const begin = p.start.across(!self.hor);
            const end = p.end.across(!self.hor);
            if (lane <= @min(begin, end) or lane >= @max(begin, end) or from == to) return c.layout;

            try self.stub(e, from, begin, lane);
            try self.segment(e, false, lane, @min(from, to) + 1, @max(from, to));
            try self.stub(e, to, end, lane);

            const turn: usize = if (self.hor) (if (from < to) @as(usize, 1) else 3) else if (from < to) 0 else 2;
            for ([_]usize{ from, to }, 0..) |coord, k| {
                const cell = self.at(lane, coord);
                if (cell.role != .none) return c.layout;
                const mask = (@as(u8, 1) << @intCast(p.d ^ (if (k == 0) @as(usize, 2) else 0))) |
                    (@as(u8, 1) << @intCast(turn ^ (k * 2)));
                cell.set((Wire{ .mask = mask, .line = e.line }).glyph(), .edge);
                cell.owners.first = e.element;
                cell.style_idx = e.style orelse c.Cell.no_style;
            }
            if (e.head.tip(p.d)) |tip| self.at(end, to).set(tip, .edge);
        }
    }
};

pub fn joint(shape: c.Shape, d: usize) Str {
    return if (shape == .diamond) ([_]Str{ "╟", "╤", "╢", "╧" })[d] else ([_]Str{ "├", "┬", "┤", "┴" })[d];
}

// Complete, two-sided, simple bipartite graphs have a guaranteed channel solution.
// Do not skip the compact router for small stars, feedback or parallel edges.
fn densePair(a: Alloc, graph: Graph) !bool {
    const edges = graph.edges.items;
    const nodes = graph.nodes.items;
    if (nodes.len < 8 or edges.len < 16) return false;
    const side = try a.alloc(u2, nodes.len);
    @memset(side, 0);
    var left: usize = 0;
    var right: usize = 0;
    for (edges, 0..) |e, i| {
        if (e.from == e.to or e.line == .invisible or side[e.from] == 2 or side[e.to] == 1) return false;
        if (side[e.from] == 0) left += 1;
        if (side[e.to] == 0) right += 1;
        side[e.from] = 1;
        side[e.to] = 2;
        for (edges[0..i]) |other| if (e.from == other.from and e.to == other.to) return false;
    }
    return left >= 4 and right >= 4 and left + right == nodes.len and left * right == edges.len;
}

fn visibleEdges(a: Alloc, edges: []const Edge) ![]const Edge {
    for (edges, 0..) |edge, i| {
        if (edge.line != .invisible) continue;
        const visible = try a.alloc(Edge, edges.len - 1);
        @memcpy(visible[0..i], edges[0..i]);
        var n = i;
        for (edges[i + 1 ..]) |e| if (e.line != .invisible) {
            visible[n] = e;
            n += 1;
        };
        return visible[0..n];
    }
    return edges;
}

pub fn render(ctx: *c.Ctx, graph: Graph, dir: Dir, scoped: bool) c.Err!Grid {
    if (graph.nodes.items.len == 0) return c.bad;
    // Try shared-bus Sugiyama layout first for clean standard-height nodes and
    // straight fanout/fanin trees when there is no ambiguous many-to-many crossing.
    if (ctx.cols < 3) return error.TooWide;
    if (!scoped and try densePair(ctx.a, graph)) return attempt(ctx, graph, dir, .channel, false, null);
    const styled = for (graph.edges.items) |e| {
        if (e.style != null) break true;
    } else false;
    if (!scoped and !styled and graph.nodes.items.len >= 3 and graph.edges.items.len >= 2) {
        const bus = tryBusLayout(ctx, graph, dir) catch |err| switch (err) {
            error.TooWide, error.LayoutUnsupported => null,
            else => return err,
        };
        if (bus) |art| return art;
        try ctx.work.candidate();
    }
    // A guided candidate either keeps every wire forward and separate,
    // with captions in the drawing, or yields to the general router.
    if (!scoped and graph.edges.items.len >= 2) {
        const rects = try ctx.a.alloc(Rect, graph.nodes.items.len);
        @memset(rects, .{});
        const last = try rank(ctx.a, graph.edges.items, rects);
        if (try lanes.Plan.init(ctx.a, rects, graph.edges.items, last, dir == .lr or dir == .rl)) |plan| {
            if (attempt(ctx, graph, dir, .{ .guided = &plan }, false, null)) |art| return art else |err| switch (err) {
                error.LayoutUnsupported, error.TooWide => {},
                else => return err,
            }
            try ctx.work.candidate();
        }
    }
    for ([_]Mode{ .normal, .spread, .channel }) |mode| {
        if (mode != .normal) try ctx.work.candidate();
        return attempt(ctx, graph, dir, mode, scoped, null) catch |err| if (err == c.layout) continue else return err;
    }
    return c.layout;
}

fn absDiff(a: usize, b: usize) usize {
    return @max(a, b) - @min(a, b);
}

// Shared-bus Sugiyama renderer for clean tree/DAG/feedback flowcharts without
// same-direction parallel edges, self-loops, or ambiguous bipartite crossings
const PendingBusLabel = struct {
    ei: usize,
    bus_pos: usize,
    tip_m: usize,
    dc: usize,
};

const BusCaption = struct {
    ei: usize,
    x: usize,
    y: usize,
    end: usize,
    embed: bool,
};

const BusLayout = struct {
    ctx: *c.Ctx,
    nodes: []const Node,
    edges: []const Edge,
    f: usize,
    hor: bool,
    rs: []Rect,
    wrapped: [][]const Str,
    last: usize,
    by_rank: []c.List(usize),
    out_adj: []usize,
    in_adj: []usize,
    can_merge_in: []bool,
    merge_has_label: []bool,
    adj_back_edges: []const usize,
    back_edges: []const usize,
    rank_gap: []const usize,
    rank_start: []const usize,
    rank_end: []const usize,
    max_x: usize,
    max_y: usize,

    fn plan(ctx: *c.Ctx, graph: Graph, dir: Dir) c.Err!?BusLayout {
        const a = ctx.a;
        const nodes = graph.nodes.items;
        const all_edges = graph.edges.items;
        const f: usize = @backingInt(dir);
        const hor = f % 2 == 0;

        const edges = try visibleEdges(a, all_edges);
        if (edges.len < 2) return null;
        if (!busGraphEligible(nodes, edges, hor)) return null;

        const rs = try a.alloc(Rect, nodes.len);
        @memset(rs, .{});
        const last = try rank(a, all_edges, rs);
        if (last == 0) return null;

        const out_adj = try a.alloc(usize, nodes.len);
        @memset(out_adj, 0);
        const in_adj = try a.alloc(usize, nodes.len);
        @memset(in_adj, 0);
        var adj_back_edges: c.List(usize) = .empty;
        var back_edges: c.List(usize) = .empty;
        const adj_back_target = try a.alloc(bool, nodes.len);
        @memset(adj_back_target, false);
        const adj_back_source = try a.alloc(bool, nodes.len);
        @memset(adj_back_source, false);

        for (edges, 0..) |e, ei| {
            if (rs[e.from].rank + 1 == rs[e.to].rank) {
                out_adj[e.from] += 1;
                in_adj[e.to] += 1;
            } else if (rs[e.from].rank > rs[e.to].rank) {
                if (e.tail != .none) return null;
                if (!hor and rs[e.from].rank == rs[e.to].rank + 1 and !adj_back_target[e.to] and !adj_back_source[e.from]) {
                    adj_back_target[e.to] = true;
                    adj_back_source[e.from] = true;
                    try adj_back_edges.append(a, ei);
                } else {
                    try back_edges.append(a, ei);
                }
            } else {
                return null;
            }
        }
        if (!validateBackEdges(edges, rs, back_edges.items, hor)) return null;
        if (!validateSourceUniformity(nodes.len, edges, hor)) return null;

        const can_merge_in = try a.alloc(bool, nodes.len);
        @memset(can_merge_in, false);
        const merge_has_label = try a.alloc(bool, nodes.len);
        @memset(merge_has_label, false);
        computeMergeTargets(nodes.len, edges, rs, out_adj, in_adj, can_merge_in, merge_has_label);

        if (!validateRankGaps(nodes.len, rs, last, hor, out_adj, in_adj, can_merge_in)) return null;

        const wrapped = try a.alloc([]const Str, nodes.len);
        for (nodes, rs, wrapped, 0..) |n, *r, *wl, i| {
            wl.* = try c.wrapLines(a, n.name, 28);
            const dim = c.measureLines(wl.*);
            r.w = dim[0] + 4;
            r.h = dim[1] + 2;
            if (!hor and in_adj[i] > 1 and !can_merge_in[i]) r.w = @max(r.w, in_adj[i] * 2 + 1);
            if (!hor and (adj_back_target[i] or adj_back_source[i])) r.w = @max(r.w, 9);
        }

        const by_rank = try orderRanks(a, edges, rs, last);
        const pos_in_rank = try a.alloc(usize, nodes.len);
        for (0..last + 1) |rk| for (by_rank[rk].items, 0..) |nid, idx| {
            pos_in_rank[nid] = idx;
        };
        if (countCrossings(edges, rs, pos_in_rank) > 0) return null;

        // Match grok-cli / lovely-mermaid: 1 blank row between stacked LR boxes, 2 cols in TD.
        const spacing: usize = if (hor) 1 else 2;
        const cross_pos = try a.alloc(usize, nodes.len);
        try relaxCrossPositions(a, edges, rs, by_rank, last, hor, spacing, cross_pos);

        const rank_gap = try computeBusRankGaps(a, edges, rs, last, hor, out_adj, in_adj, merge_has_label, adj_back_edges.items);
        const rank_start = try a.alloc(usize, last + 1);
        const rank_end = try a.alloc(usize, last + 1);
        const bounds = try placeBusNodes(a, rs, by_rank, last, f, hor, cross_pos, rank_gap, rank_start, rank_end);

        if (!backRaysClear(edges, rs, back_edges.items, hor)) return null;

        return .{
            .ctx = ctx,
            .nodes = nodes,
            .edges = edges,
            .f = f,
            .hor = hor,
            .rs = rs,
            .wrapped = wrapped,
            .last = last,
            .by_rank = by_rank,
            .out_adj = out_adj,
            .in_adj = in_adj,
            .can_merge_in = can_merge_in,
            .merge_has_label = merge_has_label,
            .adj_back_edges = adj_back_edges.items,
            .back_edges = back_edges.items,
            .rank_gap = rank_gap,
            .rank_start = rank_start,
            .rank_end = rank_end,
            .max_x = bounds[0],
            .max_y = bounds[1],
        };
    }

    fn drawNodes(self: BusLayout, g: *Grid) void {
        for (self.nodes, self.rs, self.wrapped) |n, r, wl| {
            g.owner = n.element;
            if (n.inner == null) g.claim(r.x, r.y, r.w, r.h);
            g.frame(r.x, r.y, r.w, r.h, n.shape);
            const top_y = r.y + (r.h + 1 - wl.len) / 2;
            for (wl, 0..) |line, li| {
                g.write(r.x + (r.w - c.width(line)) / 2, top_y + li, line, .text);
            }
            g.mark(self.ctx, n.id, r.x, r.y, r.w, r.h);
        }
    }

    fn busPosForRank(self: BusLayout, rk: usize) usize {
        if (self.hor) return if (self.f >= 2) self.rank_start[rk] - 1 else self.rank_end[rk];
        var has_adj_back = false;
        for (self.adj_back_edges) |ei| {
            if (self.rs[self.edges[ei].to].rank == rk) {
                has_adj_back = true;
                break;
            }
        }
        if (has_adj_back and self.rank_gap[rk] >= 4) {
            return if (self.f >= 2) self.rank_end[rk + 1] + 2 else self.rank_end[rk] + 1;
        }
        return if (self.f >= 2) self.rank_end[rk + 1] + 1 else self.rank_end[rk];
    }

    fn drawFanInMerges(self: BusLayout, g: *Grid, rk: usize, bus_pos: usize, drawn: []bool, pending_labels: *c.List(PendingBusLabel)) !void {
        const a = self.ctx.a;
        const f = self.f;
        const hor = self.hor;
        for (self.by_rank[rk + 1].items) |dst_id| {
            if (!self.can_merge_in[dst_id]) continue;
            var group: c.List(usize) = .empty;
            for (self.edges, 0..) |e, ei| {
                if (e.to == dst_id and self.rs[e.from].rank == rk) try group.append(a, ei);
            }
            if (group.items.len <= 1) continue;

            const first = self.edges[group.items[0]];
            const dr = self.rs[dst_id];
            const dst_c = dr.centerCross(hor);
            const dst_edge = rectEntryEdge(dr, f);
            const tip_m = if (f == 0 or f == 1) dst_edge - 1 else dst_edge + 1;
            const merge_bus = if (!self.merge_has_label[dst_id])
                bus_pos
            else if (hor)
                (if (f >= 2) dst_edge + 2 else dst_edge - 2)
            else
                (if (f >= 2) self.rank_end[rk + 1] + 1 else self.rank_end[rk] + 1);

            var min_c = dst_c;
            var max_c = dst_c;
            const src_cs = try a.alloc(usize, group.items.len);
            const stem_s = (Wire{ .mask = if (hor) 5 else 10, .line = first.line }).glyph();
            for (group.items, 0..) |ei, gi| {
                const e = self.edges[ei];
                g.owner = e.element;
                const sr = self.rs[e.from];
                const sc = sr.centerCross(hor);
                src_cs[gi] = sc;
                min_c = @min(min_c, sc);
                max_c = @max(max_c, sc);
                const src_edge = rectExitEdge(sr, f);
                putOriented(g, hor, src_edge, sc, joint(self.nodes[e.from].shape, f), .border);
                for (@min(src_edge, merge_bus) + 1..@max(src_edge, merge_bus)) |m| {
                    putOriented(g, hor, m, sc, stem_s, .edge);
                }
                if (e.label.len > 0) {
                    if (hor) {
                        try pending_labels.append(a, .{ .ei = ei, .bus_pos = src_edge, .tip_m = merge_bus, .dc = sc });
                    } else {
                        const label_y = if (f == 1) merge_bus - 1 else merge_bus + 1;
                        try pending_labels.append(a, .{ .ei = ei, .bus_pos = label_y, .tip_m = label_y, .dc = sc });
                    }
                }
                drawn[ei] = true;
            }

            for (min_c..max_c + 1) |cc| {
                var mask: u8 = 0;
                if (cc > min_c) mask |= if (hor) 8 else 4;
                if (cc < max_c) mask |= if (hor) 2 else 1;
                if (cc == dst_c) mask |= (@as(u8, 1) << @intCast(f));
                for (src_cs) |sc| if (sc == cc) {
                    mask |= (@as(u8, 1) << @intCast(f ^ 2));
                };
                var participants = c.Owners{};
                for (group.items, src_cs) |ei, sc| {
                    if (cc >= @min(sc, dst_c) and cc <= @max(sc, dst_c)) {
                        try participants.add(self.ctx.work.a, self.edges[ei].element);
                    }
                }
                const glyph = if (mask == 15) "┼" else (Wire{ .mask = mask, .line = first.line }).glyph();
                g.shared(if (hor) merge_bus else cc, if (hor) cc else merge_bus, glyph, .edge, participants);
            }

            var trunk = c.Owners{};
            for (group.items) |ei| try trunk.add(self.ctx.work.a, self.edges[ei].element);
            for (@min(merge_bus, dst_edge) + 1..@max(merge_bus, dst_edge)) |m| {
                g.shared(if (hor) m else dst_c, if (hor) dst_c else m, stem_s, .edge, trunk);
            }
            if (first.head.tip(f)) |tip| {
                g.shared(if (hor) tip_m else dst_c, if (hor) dst_c else tip_m, tip, .edge, trunk);
            } else {
                g.shared(if (hor) dst_edge else dst_c, if (hor) dst_c else dst_edge, joint(self.nodes[dst_id].shape, f ^ 2), .border, trunk);
            }
        }
    }

    fn drawFanOutLinks(self: BusLayout, g: *Grid, rk: usize, bus_pos: usize, drawn: []const bool, pending_labels: *c.List(PendingBusLabel)) !void {
        const a = self.ctx.a;
        const f = self.f;
        const hor = self.hor;
        const in_used = try a.alloc(usize, self.nodes.len);
        @memset(in_used, 0);

        for (self.by_rank[rk].items) |src_id| {
            var group: c.List(usize) = .empty;
            for (self.edges, 0..) |e, ei| {
                if (!drawn[ei] and e.from == src_id and self.rs[e.to].rank == rk + 1) try group.append(a, ei);
            }
            if (group.items.len == 0) continue;

            const sr = self.rs[src_id];
            var src_c = sr.centerCross(hor);
            const src_edge = rectExitEdge(sr, f);
            const group_line = self.edges[group.items[0]].line;
            var has_tail_tip: ?Str = null;
            for (group.items) |ei| {
                if (self.edges[ei].tail.tip(f ^ 2)) |t_str| has_tail_tip = t_str;
            }

            const dst_cs = try a.alloc(usize, group.items.len);
            var min_c = src_c;
            var max_c = src_c;
            for (group.items, 0..) |ei, gi| {
                const dst_id = self.edges[ei].to;
                const dr = self.rs[dst_id];
                const slot_n = self.in_adj[dst_id];
                const used_i = in_used[dst_id];
                in_used[dst_id] += 1;
                const dc = if (slot_n == 1)
                    dr.centerCross(hor)
                else blk: {
                    const span = (slot_n - 1) * 2 + 1;
                    const base_c = if (hor) dr.y else dr.x;
                    const len_c = if (hor) dr.h else dr.w;
                    break :blk base_c + (len_c -| span) / 2 + used_i * 2;
                };
                dst_cs[gi] = dc;
                min_c = @min(min_c, dc);
                max_c = @max(max_c, dc);
            }
            // Grok-cli 1-column snapping: eliminate tiny 1-cell stair-steps on straight 1-to-1 vertical links.
            if (!hor and group.items.len == 1 and self.in_adj[self.edges[group.items[0]].to] == 1) {
                const dc = dst_cs[0];
                if (absDiff(src_c, dc) <= 1 and dc > sr.x and dc + 1 < sr.x + sr.w) {
                    src_c = dc;
                    min_c = dc;
                    max_c = dc;
                }
            }
            var stem = c.Owners{};
            for (group.items) |ei| try stem.add(self.ctx.work.a, self.edges[ei].element);
            g.shared(if (hor) src_edge else src_c, if (hor) src_c else src_edge, has_tail_tip orelse joint(self.nodes[src_id].shape, f), if (has_tail_tip == null) .border else .edge, stem);

            const stroke_m = (Wire{ .mask = if (hor) 5 else 10, .line = group_line }).glyph();
            for (@min(src_edge, bus_pos) + 1..@max(src_edge, bus_pos)) |m| {
                g.shared(if (hor) m else src_c, if (hor) src_c else m, stroke_m, .edge, stem);
            }

            if (min_c == max_c) {
                g.shared(if (hor) bus_pos else src_c, if (hor) src_c else bus_pos, stroke_m, .edge, stem);
            } else {
                for (min_c..max_c + 1) |cc| {
                    var mask: u8 = 0;
                    if (cc > min_c) mask |= if (hor) 8 else 4;
                    if (cc < max_c) mask |= if (hor) 2 else 1;
                    if (cc == src_c) mask |= (@as(u8, 1) << @intCast(f ^ 2));
                    for (dst_cs) |dc| if (dc == cc) {
                        mask |= (@as(u8, 1) << @intCast(f));
                    };
                    var participants = c.Owners{};
                    for (group.items, dst_cs) |ei, dc| {
                        if (cc >= @min(src_c, dc) and cc <= @max(src_c, dc)) {
                            try participants.add(self.ctx.work.a, self.edges[ei].element);
                        }
                    }
                    const glyph = if (mask == 15) "┼" else (Wire{ .mask = mask, .line = group_line }).glyph();
                    g.shared(if (hor) bus_pos else cc, if (hor) cc else bus_pos, glyph, .edge, participants);
                }
            }

            for (group.items, dst_cs) |ei, dc| {
                const e = self.edges[ei];
                g.owner = e.element;
                const dst_edge = rectEntryEdge(self.rs[e.to], f);
                for (@min(bus_pos, dst_edge) + 1..@max(bus_pos, dst_edge)) |m| {
                    putOriented(g, hor, m, dc, stroke_m, .edge);
                }
                const tip_m = if (f == 0 or f == 1) dst_edge - 1 else dst_edge + 1;
                if (e.head.tip(f)) |tip| {
                    putOriented(g, hor, tip_m, dc, tip, .edge);
                } else {
                    putOriented(g, hor, dst_edge, dc, joint(self.nodes[e.to].shape, f ^ 2), .border);
                }
                if (e.label.len > 0) {
                    try pending_labels.append(a, .{ .ei = ei, .bus_pos = bus_pos, .tip_m = tip_m, .dc = dc });
                }
            }
        }
    }

    fn drawAdjReturns(self: BusLayout, g: *Grid, returns: *paths.Returns, pending_labels: *c.List(PendingBusLabel)) !void {
        if (self.hor) return;
        const f = self.f;
        const rev_d: usize = f ^ 2;
        for (self.adj_back_edges) |ei| {
            const e = self.edges[ei];
            g.owner = e.element;
            const sr = self.rs[e.from];
            const dr = self.rs[e.to];
            const stroke_h = (Wire{ .mask = 5, .line = e.line }).glyph();
            const stroke_v = (Wire{ .mask = 10, .line = e.line }).glyph();
            const tx = @min(dr.x + dr.w - 2, dr.centerCross(false) + 2);
            const bx0 = @min(sr.x + sr.w - 2, sr.centerCross(false) + 2);
            const bx = if (absDiff(bx0, tx) <= 1 and tx > sr.x and tx + 1 < sr.x + sr.w) tx else bx0;
            const fy = if (f == 1) sr.y else sr.y + sr.h - 1;
            const head_row = if (f == 1) dr.y + dr.h else dr.y - 1;

            const rk_idx = self.rs[e.to].rank;
            returns.put(bx, fy, joint(self.nodes[e.from].shape, rev_d), .border);
            if (bx == tx) {
                for (@min(head_row, fy) + 1..@max(head_row, fy)) |py| returns.put(bx, py, stroke_v, .edge);
            } else {
                const jog_off: usize = if (self.rank_gap[rk_idx] >= 4) 2 else 1;
                const jog_y = if (f == 1) head_row + jog_off else head_row - jog_off;
                for (@min(jog_y, fy) + 1..@max(jog_y, fy)) |py| returns.put(bx, py, stroke_v, .edge);
                for (@min(bx, tx) + 1..@max(bx, tx)) |px| returns.put(px, jog_y, stroke_h, .edge);
                const corner_src = if (f == 1) (if (bx < tx) @as(u8, 3) else 6) else (if (bx < tx) @as(u8, 9) else 12);
                const corner_dst = if (f == 1) (if (tx < bx) @as(u8, 9) else 12) else (if (tx < bx) @as(u8, 3) else 6);
                returns.put(bx, jog_y, (Wire{ .mask = corner_src, .line = e.line }).glyph(), .edge);
                returns.put(tx, jog_y, (Wire{ .mask = corner_dst, .line = e.line }).glyph(), .edge);
                for (@min(head_row, jog_y) + 1..@max(head_row, jog_y)) |py| returns.put(tx, py, stroke_v, .edge);
            }
            if (e.head.tip(rev_d)) |tip| {
                returns.put(tx, head_row, tip, .edge);
            } else {
                returns.put(tx, head_row, stroke_v, .edge);
                returns.put(tx, if (f == 1) dr.y + dr.h - 1 else dr.y, joint(self.nodes[e.to].shape, f), .border);
            }
            try pending_labels.append(self.ctx.a, .{ .ei = ei, .bus_pos = head_row, .tip_m = head_row, .dc = tx });
        }
    }

    fn drawBackEdges(self: BusLayout, g: *Grid, returns: *paths.Returns, captions: *c.List(BusCaption), lane_step: usize) !void {
        const back_target_used = try self.ctx.a.alloc(bool, self.nodes.len);
        @memset(back_target_used, false);
        for (self.back_edges, 0..) |ei, bi| {
            const e = self.edges[ei];
            g.owner = e.element;
            const sr = self.rs[e.from];
            const dr = self.rs[e.to];
            const stroke_h = (Wire{ .mask = 5, .line = e.line }).glyph();
            const stroke_v = (Wire{ .mask = 10, .line = e.line }).glyph();
            if (self.hor) {
                try self.drawHorizontalBackEdge(g, returns, captions, back_target_used, ei, bi, lane_step, sr, dr, stroke_h, stroke_v);
            } else {
                try self.drawVerticalBackEdge(g, returns, captions, back_target_used, ei, bi, lane_step, sr, dr, stroke_h, stroke_v);
            }
        }
    }

    fn drawHorizontalBackEdge(
        self: BusLayout,
        g: *Grid,
        returns: *paths.Returns,
        captions: *c.List(BusCaption),
        back_target_used: []bool,
        ei: usize,
        bi: usize,
        lane_step: usize,
        sr: Rect,
        dr: Rect,
        stroke_h: Str,
        stroke_v: Str,
    ) !void {
        const e = self.edges[ei];
        const lane_y = self.max_y + 1 + bi * lane_step;
        const sx = sr.x + (sr.w - 1) / 2;
        const dx = dr.x + (dr.w - 1) / 2;
        const s_bot = sr.y + sr.h - 1;
        const d_bot = dr.y + dr.h - 1;

        returns.put(sx, s_bot, joint(self.nodes[e.from].shape, 1), .border);
        for (s_bot + 1..lane_y) |py| returns.put(sx, py, stroke_v, .edge);
        const lo = @min(sx, dx);
        const hi = @max(sx, dx);
        for (lo + 1..hi) |px| returns.put(px, lane_y, stroke_h, .edge);
        returns.put(lo, lane_y, (Wire{ .mask = 9, .line = e.line }).glyph(), .edge);
        returns.put(hi, lane_y, (Wire{ .mask = 12, .line = e.line }).glyph(), .edge);
        if (back_target_used[e.to]) {
            var py = lane_y - 1;
            while (py > d_bot) : (py -= 1) {
                const cell = g.at(dx, py);
                if (cell.role == .edge and (cell.stroke == .east_north or cell.stroke == .heavy_en or cell.stroke == .north_west or cell.stroke == .heavy_nw)) {
                    const tee: Str = if (cell.stroke == .east_north or cell.stroke == .heavy_en) "├" else "┤";
                    for (d_bot + @as(usize, @intFromBool(e.head != .none))..py + 1) |row| try g.at(dx, row).owners.add(self.ctx.work.a, e.element);
                    returns.put(dx, py, tee, .edge);
                    break;
                }
                returns.put(dx, py, stroke_v, .edge);
            }
        } else {
            back_target_used[e.to] = true;
            for (d_bot + 1 + @as(usize, @intFromBool(e.head != .none))..lane_y) |py| returns.put(dx, py, stroke_v, .edge);
            if (e.head.tip(3)) |tip| {
                returns.put(dx, d_bot + 1, tip, .edge);
            } else {
                returns.put(dx, d_bot, joint(self.nodes[e.to].shape, 1), .border);
            }
        }
        if (e.label.len > 0) try captions.append(self.ctx.a, .{ .ei = ei, .x = lo + 1, .y = lane_y, .end = hi, .embed = true });
    }

    fn drawVerticalBackEdge(
        self: BusLayout,
        g: *Grid,
        returns: *paths.Returns,
        captions: *c.List(BusCaption),
        back_target_used: []bool,
        ei: usize,
        bi: usize,
        lane_step: usize,
        sr: Rect,
        dr: Rect,
        stroke_h: Str,
        stroke_v: Str,
    ) !void {
        const e = self.edges[ei];
        const lane_x = self.max_x + 1 + bi * lane_step;
        const sy = sr.y + (sr.h - 1) / 2;
        const dy = dr.y + (dr.h - 1) / 2;
        const s_right = sr.x + sr.w - 1;
        const d_right = dr.x + dr.w - 1;

        returns.put(s_right, sy, joint(self.nodes[e.from].shape, 0), .border);
        for (s_right + 1..lane_x) |px| returns.put(px, sy, stroke_h, .edge);
        const lo = @min(sy, dy);
        const hi = @max(sy, dy);
        for (lo + 1..hi) |py| returns.put(lane_x, py, stroke_v, .edge);
        returns.put(lane_x, lo, (Wire{ .mask = 6, .line = e.line }).glyph(), .edge);
        returns.put(lane_x, hi, (Wire{ .mask = 12, .line = e.line }).glyph(), .edge);
        if (back_target_used[e.to]) {
            var px = lane_x - 1;
            while (px > d_right) : (px -= 1) {
                const cell = g.at(px, dy);
                if (cell.role == .edge and (cell.stroke == .south_west or cell.stroke == .heavy_sw or cell.stroke == .north_west or cell.stroke == .heavy_nw)) {
                    const tee: Str = if (cell.stroke == .south_west or cell.stroke == .heavy_sw) "┬" else "┴";
                    for (d_right + @as(usize, @intFromBool(e.head != .none))..px + 1) |col| try g.at(col, dy).owners.add(self.ctx.work.a, e.element);
                    returns.put(px, dy, tee, .edge);
                    break;
                }
                returns.put(px, dy, stroke_h, .edge);
            }
        } else {
            back_target_used[e.to] = true;
            for (d_right + 1 + @as(usize, @intFromBool(e.head != .none))..lane_x) |px| returns.put(px, dy, stroke_h, .edge);
            if (e.head.tip(2)) |tip| {
                returns.put(d_right + 1, dy, tip, .edge);
            } else {
                returns.put(d_right, dy, joint(self.nodes[e.to].shape, 0), .border);
            }
        }
        if (e.label.len > 0 and dy > 0) try captions.append(self.ctx.a, .{ .ei = ei, .x = d_right + 2, .y = dy - 1, .end = lane_x, .embed = false });
    }

    fn placeCaptions(self: BusLayout, g: *Grid, captions: []const BusCaption, inlined: []bool) void {
        for (captions) |cap| {
            g.owner = self.edges[cap.ei].element;
            const text = self.edges[cap.ei].label;
            const lw = paths.inlineWidth(text);
            if (lw == 0) continue;
            const len = cap.end -| cap.x;
            if (cap.embed) {
                if (len >= lw + 3) inlined[cap.ei] = paths.embed(g, cap.x + (len - lw - 2) / 2, cap.y, text, lw, null);
                continue;
            }
            const x = cap.x + (len -| lw) / 2;
            if (x + lw > g.w) continue;
            for (x -| 1..@min(g.w, x + lw + 1)) |px| {
                if (g.at(px, cap.y).role != .none) break;
            } else {
                g.write(x, cap.y, text, .edgeLabel);
                inlined[cap.ei] = true;
            }
        }
    }

    fn placePendingLabels(self: BusLayout, g: *Grid, pending_labels: []const PendingBusLabel, inlined: []bool) void {
        for (pending_labels) |pl| {
            const e = self.edges[pl.ei];
            g.owner = e.element;
            if (!self.hor) {
                inlined[pl.ei] = paths.besidePort(g, pl.dc, pl.tip_m, e);
                continue;
            }
            const lw = paths.inlineWidth(e.label);
            if (lw == 0 or pl.dc == 0) continue;
            const seg_lo = @min(pl.bus_pos, pl.tip_m) + 1;
            const seg_hi = @max(pl.bus_pos, pl.tip_m);
            const bias: usize = @intFromBool(pl.bus_pos < pl.tip_m);
            const cand_x = if (seg_hi > seg_lo + lw)
                seg_lo + (seg_hi - seg_lo - lw + bias) / 2
            else
                (if (self.f == 0) pl.bus_pos + 1 else pl.tip_m + 1);
            if (cand_x + lw > g.w) continue;
            if (!horizontalLabelSlotClear(g, cand_x, pl.dc - 1, lw)) continue;
            g.write(cand_x, pl.dc - 1, e.label, .edgeLabel);
            inlined[pl.ei] = true;
        }
    }
};

fn rectExitEdge(r: Rect, f: usize) usize {
    return switch (f) {
        0 => r.x + r.w - 1,
        2 => r.x,
        1 => r.y + r.h - 1,
        else => r.y,
    };
}

fn rectEntryEdge(r: Rect, f: usize) usize {
    return switch (f) {
        0 => r.x,
        2 => r.x + r.w - 1,
        1 => r.y,
        else => r.y + r.h - 1,
    };
}

fn putOriented(g: *Grid, hor: bool, major: usize, cross: usize, glyph: Str, role: c.Role) void {
    if (hor) g.put(major, cross, glyph, role) else g.put(cross, major, glyph, role);
}

fn busGraphEligible(nodes: []const Node, edges: []const Edge, hor: bool) bool {
    for (nodes) |n| if (n.inner != null) return false;
    for (edges) |e| if (e.from == e.to) return false;
    // Reject same-direction parallel edges; opposite-direction pairs (u->v and v->u)
    // are allowed in vertical mode where v->u routes as a clean local adjacent return.
    for (edges, 0..) |e1, i| {
        for (edges[i + 1 ..]) |e2| {
            if (e1.from == e2.from and e1.to == e2.to) return false;
            if (hor and e1.from == e2.to and e1.to == e2.from) return false;
        }
    }
    return true;
}

fn validateBackEdges(edges: []const Edge, rs: []const Rect, back_edges: []usize, hor: bool) bool {
    if (back_edges.len > 4) return false;
    for (back_edges, 0..) |*ei1, bi| {
        for (back_edges[bi + 1 ..]) |*ei2| {
            const u = edges[ei1.*];
            const v = edges[ei2.*];
            if (u.from == v.from) return false;
            if (u.to != v.to) continue;
            if (u.head != v.head or u.line != v.line) return false;
            // Route nearer sources first so their drops never cross a longer return.
            if (hor and rs[u.from].rank > rs[v.from].rank) std.mem.swap(usize, ei1, ei2);
        }
    }
    return true;
}

fn validateSourceUniformity(node_count: usize, edges: []const Edge, hor: bool) bool {
    // Absence of a marker matters too: a mixed branch must keep separate ports.
    for (0..node_count) |src_id| {
        var seen_tail: ?Head = null;
        var seen_line: ?Line = null;
        for (edges) |e| {
            if (e.from != src_id) continue;
            if (!hor and e.tail != .none) return false;
            if (seen_tail != null and seen_tail.? != e.tail) return false;
            if (seen_line != null and seen_line.? != e.line) return false;
            seen_line = e.line;
            seen_tail = e.tail;
        }
    }
    return true;
}

fn computeMergeTargets(
    node_count: usize,
    edges: []const Edge,
    rs: []const Rect,
    out_adj: []const usize,
    in_adj: []const usize,
    can_merge_in: []bool,
    merge_has_label: []bool,
) void {
    // Determine which fan-in targets can merge cleanly onto a single centered arrow
    // (uniform-head edges from single-output sources in the previous rank; any
    // branch labels are placed on each branch's own stem BEFORE the merge point).
    for (0..node_count) |dst_id| {
        if (in_adj[dst_id] <= 1) continue;
        var ok_merge = true;
        var has_lbl = false;
        var first_head: ?Head = null;
        var first_line: ?Line = null;
        for (edges) |e| {
            if (e.to != dst_id or rs[e.from].rank + 1 != rs[dst_id].rank) continue;
            if (first_head == null) first_head = e.head;
            if (first_line == null) first_line = e.line;
            if (e.line != first_line.? or e.head != first_head.? or e.tail != .none or out_adj[e.from] > 1) {
                ok_merge = false;
                break;
            }
            if (e.label.len != 0) has_lbl = true;
        }
        can_merge_in[dst_id] = ok_merge;
        merge_has_label[dst_id] = ok_merge and has_lbl;
    }
}

fn validateRankGaps(
    node_count: usize,
    rs: []const Rect,
    last: usize,
    hor: bool,
    out_adj: []const usize,
    in_adj: []const usize,
    can_merge_in: []const bool,
) bool {
    // Disallow any rank gap with multiple fanout sources (keeps A&B -> C&D, 4x4, 8x8 on multi-port router);
    // in horizontal mode, allow fan-in only when every fan-in target merges cleanly onto a single center port.
    for (0..last) |rk| {
        var multi_out_sources: usize = 0;
        var total_in_multi: usize = 0;
        for (0..node_count) |i| {
            if (rs[i].rank == rk and out_adj[i] > 1) multi_out_sources += 1;
            if (rs[i].rank == rk + 1 and in_adj[i] > 1) {
                total_in_multi += 1;
                if (hor and !can_merge_in[i]) return false;
            }
        }
        if (multi_out_sources > 1) return false;
        if (hor and total_in_multi > 1) return false;
        if (hor and multi_out_sources > 0 and total_in_multi > 0) return false;
    }
    return true;
}

fn computeBusRankGaps(
    a: Alloc,
    edges: []const Edge,
    rs: []const Rect,
    last: usize,
    hor: bool,
    out_adj: []const usize,
    in_adj: []const usize,
    merge_has_label: []const bool,
    adj_back_edges: []const usize,
) ![]usize {
    const rank_gap = try a.alloc(usize, last);
    for (0..last) |rk| {
        var max_lbl: usize = 0;
        var has_branch = false;
        var has_adj_back = false;
        var has_labeled_merge = false;
        for (edges) |e| if (rs[e.from].rank == rk and rs[e.to].rank == rk + 1) {
            max_lbl = @max(max_lbl, paths.inlineWidth(e.label));
            if (out_adj[e.from] > 1 or in_adj[e.to] > 1) has_branch = true;
            if (merge_has_label[e.to]) has_labeled_merge = true;
        };
        for (adj_back_edges) |ei| {
            if (rs[edges[ei].to].rank == rk) has_adj_back = true;
        }
        rank_gap[rk] = if (hor)
            @max(@as(usize, 4), if (max_lbl > 0) max_lbl + (if (has_labeled_merge) @as(usize, 4) else 3) else 0)
        else if (has_adj_back and has_branch)
            @as(usize, 4)
        else if (has_adj_back or has_labeled_merge)
            @as(usize, 3)
        else
            @as(usize, 2);
    }
    return rank_gap;
}

fn placeBusNodes(
    a: Alloc,
    rs: []Rect,
    by_rank: []const c.List(usize),
    last: usize,
    f: usize,
    hor: bool,
    cross_pos: []const usize,
    rank_gap: []const usize,
    rank_start: []usize,
    rank_end: []usize,
) ![2]usize {
    const extent = try a.alloc(usize, last + 1);
    @memset(extent, 0);
    for (rs) |r| extent[r.rank] = @max(extent[r.rank], r.along(hor));

    const rim: usize = 1;
    var pos: usize = rim;
    for (0..last + 1) |l| {
        const k = if (f >= 2) last - l else l;
        rank_start[k] = pos;
        rank_end[k] = pos + extent[k];
        for (by_rank[k].items) |nid| {
            const r = &rs[nid];
            const major_p = pos + (extent[k] - r.along(hor)) / 2;
            r.x = if (hor) major_p else rim + cross_pos[nid];
            r.y = if (hor) rim + cross_pos[nid] else major_p;
        }
        if (l < last) {
            const gap_k = if (f >= 2) k - 1 else k;
            pos += extent[k] + rank_gap[gap_k];
        } else {
            pos += extent[k];
        }
    }

    var max_x: usize = 0;
    var max_y: usize = 0;
    for (rs) |r| {
        max_x = @max(max_x, r.x + r.w);
        max_y = @max(max_y, r.y + r.h);
    }
    return .{ max_x, max_y };
}

fn backRaysClear(edges: []const Edge, rs: []const Rect, back_edges: []const usize, hor: bool) bool {
    // Verify every back-edge has an unobstructed straight ray to the external lane
    // (downward to bottom lane for LR/RL, rightward to right lane for TD/BT).
    for (back_edges) |ei| {
        const e = edges[ei];
        for ([_]usize{ e.from, e.to }) |nid| {
            const nr = rs[nid];
            const ray_c = if (hor) nr.x + (nr.w - 1) / 2 else nr.y + (nr.h - 1) / 2;
            const ray_start = if (hor) nr.y + nr.h else nr.x + nr.w;
            for (rs, 0..) |other, oi| {
                if (oi == nid) continue;
                if (hor) {
                    if (other.y >= ray_start and ray_c >= other.x and ray_c < other.x + other.w) return false;
                } else {
                    if (other.x >= ray_start and ray_c >= other.y and ray_c < other.y + other.h) return false;
                }
            }
        }
    }
    return true;
}

fn horizontalLabelSlotClear(g: *const Grid, x: usize, y: usize, lw: usize) bool {
    for (x..x + lw) |col| {
        if (g.at(col, y).role != .none) return false;
    }
    if (x > 0) {
        const left_role = g.at(x - 1, y).role;
        if (left_role == .edge or left_role == .edgeLabel or left_role == .text) return false;
    }
    if (x + lw < g.w) {
        const right_role = g.at(x + lw, y).role;
        if (right_role == .edge or right_role == .edgeLabel or right_role == .text) return false;
    }
    return true;
}

// (leaves 2x2/4x4/8x8 dense channels to the multi-port router so every wire stays traceable).
fn tryBusLayout(ctx: *c.Ctx, graph: Graph, dir: Dir) c.Err!?Grid {
    const bus = try BusLayout.plan(ctx, graph, dir) orelse return null;
    const a = ctx.a;
    const rim: usize = 1;
    // Bottom lanes embed labels in the line, so they can occupy consecutive rows.
    const lane_step: usize = if (bus.hor) 1 else 2;
    const back_extra = if (bus.back_edges.len > 0) bus.back_edges.len * lane_step + 2 else 0;
    var vertical_label_extra: usize = 0;
    if (!bus.hor) {
        for (bus.edges) |e| vertical_label_extra = @max(vertical_label_extra, paths.inlineWidth(e.label));
    }
    const w = bus.max_x + rim + (if (!bus.hor) back_extra + vertical_label_extra else 0);
    const h = bus.max_y + rim + (if (bus.hor) back_extra else 0);

    var unbounded = ctx.*;
    unbounded.cols = std.math.maxInt(usize);
    var g = Grid.init(&unbounded, w, h) catch |err| if (err == c.limit) return null else return err;

    bus.drawNodes(&g);

    const inlined = try a.alloc(bool, bus.edges.len);
    @memset(inlined, false);
    const drawn = try a.alloc(bool, bus.edges.len);
    @memset(drawn, false);
    var pending_labels: c.List(PendingBusLabel) = .empty;

    for (0..bus.last) |rk| {
        const bus_pos = bus.busPosForRank(rk);
        try bus.drawFanInMerges(&g, rk, bus_pos, drawn, &pending_labels);
        try bus.drawFanOutLinks(&g, rk, bus_pos, drawn, &pending_labels);
    }

    var returns = paths.Returns{ .grid = &g };
    var captions: c.List(BusCaption) = .empty;
    try bus.drawAdjReturns(&g, &returns, &pending_labels);
    try bus.drawBackEdges(&g, &returns, &captions, lane_step);
    if (returns.conflict) return null;

    bus.placeCaptions(&g, captions.items, inlined);
    bus.placePendingLabels(&g, pending_labels.items, inlined);
    return try finishPaths(ctx, g, bus.nodes, bus.edges, inlined, false);
}

fn finishPaths(ctx: *c.Ctx, g: Grid, nodes: []const Node, edges: []const Edge, inlined: []const bool, flush: bool) !Grid {
    var legends = paths.Legends{};
    for (edges, inlined) |e, placed| if (!placed) {
        try legends.add(ctx.a, e, nodes, .{ e.from, e.to }, false);
    };
    return legends.finish(ctx, try g.crop(ctx.cols, flush));
}

pub fn relaxCrossPositions(
    a: Alloc,
    edges: []const Edge,
    rs: []const Rect,
    by_rank: []const c.List(usize),
    last: usize,
    hor: bool,
    spacing: usize,
    cross_pos: []usize,
) !void {
    const rank_span = try a.alloc(usize, last + 1);
    var max_span: usize = 0;
    for (0..last + 1) |rk| {
        var span: usize = 0;
        for (by_rank[rk].items, 0..) |nid, idx| {
            if (idx > 0) span += spacing;
            span += rs[nid].across(hor);
        }
        rank_span[rk] = span;
        max_span = @max(max_span, span);
    }
    // Use signed coordinates during relaxation so block-centering can pull left freely without clamping bias.
    const pos_s = try a.alloc(isize, rs.len);
    for (0..last + 1) |rk| {
        var cur: isize = @intCast((max_span - rank_span[rk]) / 2);
        for (by_rank[rk].items) |nid| {
            pos_s[nid] = cur;
            cur += @intCast(rs[nid].across(hor) + spacing);
        }
    }

    const Block = struct {
        start: usize,
        end: usize,
        span: isize,
        origin_sum: isize,
        count: isize,
        fn x(self: @This()) isize {
            return @divFloor(self.origin_sum * 2 + self.count, self.count * 2);
        }
    };

    const sp_s: isize = @intCast(spacing);
    var blocks: c.List(Block) = .empty;
    for (0..6) |pass| {
        const forward = pass % 2 == 0;
        var r: usize = 0;
        while (r <= last) : (r += 1) {
            const rk = if (forward) r else last - r;
            const row = by_rank[rk].items;
            if (row.len == 0) continue;
            blocks.clearRetainingCapacity();
            for (row, 0..) |nid, idx| {
                const len_s: isize = @intCast(rs[nid].across(hor));
                const half_s: isize = @divTrunc(len_s - 1, 2);
                var sum: isize = 0;
                var cnt: isize = 0;
                for (edges) |e| {
                    if (rs[e.from].rank >= rs[e.to].rank) continue;
                    const nb: ?usize = if (forward and e.to == nid)
                        e.from
                    else if (!forward and e.from == nid)
                        e.to
                    else
                        null;
                    if (nb) |other| {
                        const o_len: isize = @intCast(rs[other].across(hor));
                        sum += pos_s[other] + @divTrunc(o_len - 1, 2);
                        cnt += 1;
                    }
                }
                const want_x: isize = if (cnt > 0) @divFloor(sum * 2 + cnt, cnt * 2) - half_s else pos_s[nid];
                try blocks.append(a, .{
                    .start = idx,
                    .end = idx + 1,
                    .span = len_s,
                    .origin_sum = want_x,
                    .count = 1,
                });
                // Pool Adjacent Violators: merge colliding neighbors into one centered block.
                while (blocks.items.len >= 2) {
                    const last_i = blocks.items.len - 1;
                    const prev = blocks.items[last_i - 1];
                    const cur = blocks.items[last_i];
                    if (prev.x() + prev.span + sp_s <= cur.x()) break;
                    const offset = prev.span + sp_s;
                    blocks.items[last_i - 1] = .{
                        .start = prev.start,
                        .end = cur.end,
                        .span = offset + cur.span,
                        .origin_sum = prev.origin_sum + (cur.origin_sum - offset * cur.count),
                        .count = prev.count + cur.count,
                    };
                    _ = blocks.pop();
                }
            }
            for (blocks.items) |blk| {
                var cur_x = blk.x();
                for (row[blk.start..blk.end]) |nid| {
                    pos_s[nid] = cur_x;
                    cur_x += @intCast(rs[nid].across(hor) + spacing);
                }
            }
        }
    }

    var min_p: isize = std.math.maxInt(isize);
    for (pos_s) |p| min_p = @min(min_p, p);
    for (pos_s, cross_pos) |p, *dst| dst.* = @intCast(p - min_p);
}

/// Resolve lane order after assigning ports. Compact only when the independent
/// low-crossing tracks do not fit. The gap is the only dimension that changes.
fn planTracks(a: Alloc, rs: []Rect, ports: []Port, edges: []const Edge, hor: bool, reverse: bool, pack: bool) !usize {
    const tracks = try a.alloc(paths.Track, ports.len);
    for (edges, ports, tracks) |e, p, *track| {
        const u = rs[e.from].port(p.d_out, 2);
        const v = rs[e.to].port(p.d_in, 2);
        track.* = .{ .a = u.across(hor), .b = v.across(hor) };
    }
    for (rs) |*r| r.used = @splat(0);
    const count = try paths.schedule(a, tracks, pack);
    for (ports, tracks) |*p, track| p.track = if (reverse) count - 1 - track.slot else track.slot;
    return count;
}

// A shortcut and a one-rank edge can point at the same position but must
// leave on different sides. Sort ports, never the edges that own the labels.
fn rankPorts(a: Alloc, rs: []Rect, ports: []Port, edges: []const Edge, plan: ?*const lanes.Plan) !void {
    const hor = ports[0].d_out % 2 == 0;
    const Slope = struct {
        index: usize,
        dx: isize,
        ranks: isize,
        side: lanes.Side,
        column: usize,

        fn less(incoming: bool, lhs: @This(), rhs: @This()) bool {
            if (lhs.side != rhs.side) return @backingInt(lhs.side) < @backingInt(rhs.side);
            if (lhs.side != .local) return lhs.column < rhs.column;
            const l = lhs.dx * rhs.ranks;
            const r = rhs.dx * lhs.ranks;
            // Collinear shortcuts should bypass the intervening boxes on
            // the same side at both ends, regardless of declaration order.
            if (l == r) return lhs.ranks > rhs.ranks;
            return if (incoming) l > r else l < r;
        }
    };
    const order = try a.alloc(Slope, edges.len);
    for (edges, order, 0..) |e, *item, i| {
        const from = rs[e.from];
        const to = rs[e.to];
        item.* = .{
            .index = i,
            .dx = @as(isize, @intCast(to.centerCross(hor))) - @as(isize, @intCast(from.centerCross(hor))),
            .ranks = @intCast(to.rank - from.rank),
            .side = if (plan) |layout| layout.lanes[i].side else .local,
            .column = if (plan) |layout| layout.lanes[i].cross else 0,
        };
    }
    for ([_]bool{ false, true }) |incoming| {
        std.mem.sort(Slope, order, incoming, Slope.less);
        for (order) |item| {
            const e = edges[item.index];
            const p = &ports[item.index];
            const r = &rs[if (incoming) e.to else e.from];
            const d = if (incoming) p.d_in else p.d_out;
            const n = r.count[d];
            const stride = r.portStride(hor, n, plan != null);
            var point = r.port(d, stride);
            // Snap a local branch to a single opposite port if its center
            // lies inside this port's slot. Keep the outer lanes in order.
            if (!hor and plan != null and item.side == .local and n > 1 and stride > 2) {
                const other = rs[if (incoming) e.from else e.to];
                const x = other.centerCross(false);
                if (other.count[d ^ 2] == 1 and x > r.x and x + 1 < r.x + r.w and absDiff(x, point.x) <= stride / 2)
                    point.x = x;
            }
            if (incoming) p.b = point else p.a = point;
        }
    }
}

// Stretch the existing alignment, not the boxes. A wider gap makes room for
// captions between through wires without separating nodes on the same axis.
fn spreadColumns(a: Alloc, rs: []Rect, edges: []const Edge, width: usize, budget: usize, desired_span: usize) !usize {
    if (desired_span == 0 or budget <= width) return width;
    var left = width;
    var right: usize = 0;
    for (rs) |r| {
        left = @min(left, r.centerCross(false));
        right = @max(right, r.centerCross(false));
    }
    const span = right - left;
    if (span == 0) return @min(budget, width + @min(desired_span, paths.max_inline_width));
    const extra = @min(budget - width, desired_span -| span);
    if (extra == 0) return width;
    const shifts = try a.alloc(usize, rs.len);
    for (rs, shifts) |r, *dx| dx.* = (r.centerCross(false) - left) * extra / span;

    // Straight links have no horizontal run for a caption. When space is
    // tight, leave their text to the right and compress the preceding gaps
    // instead. Capping the entire prefix preserves order and box clearance.
    for (edges) |e| {
        const x = rs[e.from].centerCross(false);
        if (x == right or x != rs[e.to].centerCross(false)) continue;
        const tw = paths.inlineWidth(e.label);
        if (tw == 0) continue;
        const cap = (right + extra) -| (x + tw + 2);
        for (rs, shifts) |r, *dx| {
            if (r.centerCross(false) <= x) dx.* = @min(dx.*, cap);
        }
    }
    for (rs, shifts) |*r, dx| r.x += dx;
    return width + extra;
}

pub const Band = struct { element: c.Id, id: Str, title: Str };

/// Two complete sibling groups can share the ordinary channel solver. Reserve a
/// border and an empty cell between each rank and the external routing area.
pub fn groupedChannels(ctx: *c.Ctx, graph: Graph, dir: Dir, bands: [2]Band) c.Err!?Grid {
    if (!try densePair(ctx.a, graph)) return null;
    return try attempt(ctx, graph, dir, .channel, false, bands);
}

fn drawNodes(ctx: *c.Ctx, g: *Grid, nodes: []const Node, rs: []const Rect, wrapped: []const []const Str) !void {
    for (nodes, rs, wrapped) |n, r, wl| {
        g.owner = n.element;
        if (n.inner == null) g.claim(r.x, r.y, r.w, r.h);
        g.frame(r.x, r.y, r.w, r.h, n.shape);
        if (n.inner) |inner| {
            const extra: usize = @intFromBool(r.count[3] > 0);
            g.write(r.x + 1, r.y + extra, try c.fmt(ctx.a, " {s} ", .{n.name}), .text);
            g.markFrame(ctx, n.id, r.x, r.y, r.w, r.h);
            if (extra != 0) g.mark(ctx, n.id, r.x + 1, r.y + extra, c.width(n.name) + 2, 1);
            g.blit(r.x + (r.w - inner.w) / 2, r.y + 1 + extra + (r.h - 2 - extra - inner.h) / 2, inner);
        } else {
            const top_y = r.y + (r.h + 1 - wl.len) / 2;
            for (wl, 0..) |line, li| {
                g.write(r.x + (r.w - c.width(line)) / 2, top_y + li, line, .text);
            }
            g.mark(ctx, n.id, r.x, r.y, r.w, r.h);
        }
    }
}

fn attempt(ctx: *c.Ctx, graph: Graph, dir: Dir, mode: Mode, frames: bool, bands: ?[2]Band) c.Err!Grid {
    const a = ctx.a;
    const nodes = graph.nodes.items;
    const all_edges = graph.edges.items;
    const f: usize = @backingInt(dir);
    const hor = f % 2 == 0;
    const guided = if (mode == .guided) mode.guided else null;
    const clearance: usize = if (mode == .normal or guided != null) 0 else 3;
    const stride: usize = if (clearance == 0) 1 else 2;
    const rs = if (guided) |plan| plan.rects else try a.alloc(Rect, nodes.len);
    const last = if (guided) |plan| plan.ranks.len - 1 else blk: {
        @memset(rs, .{});
        break :blk try rank(a, all_edges, rs);
    };
    const edges = try visibleEdges(a, all_edges);
    const ports = try a.alloc(Port, edges.len);
    var feedback = false;
    var skips_rank = false;
    for (edges, ports) |e, *p| {
        if (rs[e.from].rank >= rs[e.to].rank) feedback = true;
        if (rs[e.to].rank > rs[e.from].rank + 1) skips_rank = true;
        const d = if (rs[e.from].rank > rs[e.to].rank) f ^ 2 else f;
        p.* = .{ .d = d, .d_out = d, .d_in = d ^ 2 };
        rs[e.from].count[p.d_out] += 1;
        rs[e.to].count[p.d_in] += 1;
    }
    const wrapped = try a.alloc([]const Str, nodes.len);
    var shapes = false;
    var max_ports: usize = 0;
    for (nodes, rs, wrapped) |n, *r, *wl| {
        if (n.shape != .rect) shapes = true;
        if (n.inner) |inner| {
            wl.* = &.{};
            r.w = @max(c.width(n.name) + 4, inner.w + 2);
            r.h = inner.h + 2 + @as(usize, @intFromBool(r.count[3] != 0));
        } else {
            wl.* = try c.wrapLines(a, n.name, 28);
            const dim = c.measureLines(wl.*);
            r.w = dim[0] + 4;
            r.h = dim[1] + 2;
        }
        const k = std.mem.max(usize, &r.count);
        max_ports = @max(max_ports, k);
        const needed = 3 + (k -| 1) * stride;
        if (hor) r.h = @max(r.h, needed) else r.w = @max(r.w, needed);
    }
    if (mode == .channel and (frames or feedback or last != 1)) return c.layout;

    const isolated = f == 0 and !frames and all_edges.len == 0 and shapes;
    const use_sugiyama = !frames and mode != .channel and edges.len >= 2 and !isolated;
    const spacing: usize = if (isolated) 1 else if (use_sugiyama and clearance == 0) 2 else 3;

    const by_rank = if (guided) |plan|
        plan.ranks
    else if (use_sugiyama)
        try orderRanks(a, edges, rs, last)
    else blk: {
        const list = try a.alloc(c.List(usize), last + 1);
        @memset(list, .empty);
        for (0..nodes.len) |i| try list[rs[i].rank].append(a, i);
        break :blk list;
    };

    const extent = try a.alloc(usize, last + 1);
    @memset(extent, 0);
    for (rs) |r| extent[r.rank] = @max(extent[r.rank], r.along(hor));
    const pad: usize = if (bands != null) 2 else 0;
    if (bands) |pair| if (hor) {
        for (pair, 0..) |band, k| extent[k] = @max(extent[k], c.width(band.title));
    };

    const compact = !frames and nodes.len == 2 and edges.len == 1 and all_edges.len == 1 and !feedback and f <= 1 and (hor or rs[0].w == rs[1].w) and
        (edges[0].line == .thick or (edges[0].line == .dotted and edges[0].label.len > 0) or edges[0].tail != .none or edges[0].head == .cross or edges[0].head == .circle or shapes);
    const inline_text = if (compact) edges[0].label else "";

    const sort_ports = skips_rank and !frames and !feedback and mode == .normal;
    const shortcuts = sort_ports and !hor;
    var label_span: usize = 0;
    // Compute per-rank gaps so sparse layers stay tight while labeled/busy layers have room.
    const rank_gaps = try a.alloc(usize, @max(1, last));
    if (guided == null) for (0..last) |rk| {
        if (mode == .channel) {
            rank_gaps[rk] = edges.len + 3 + 2 * pad;
        } else if (compact) {
            rank_gaps[rk] = if (hor) @max(4, c.width(inline_text) + 3) else 2;
        } else if (use_sugiyama) {
            var crossing_edges: usize = 0;
            var max_lbl: usize = 0;
            var caption_cols: usize = 0;
            for (edges) |e| {
                const lo = @min(rs[e.from].rank, rs[e.to].rank);
                const hi = @max(rs[e.from].rank, rs[e.to].rank);
                if (lo <= rk and rk < hi) {
                    crossing_edges += 1;
                    const lw = paths.inlineWidth(e.label);
                    if (lw > 0) {
                        max_lbl = @max(max_lbl, lw);
                        caption_cols += lw + 2;
                    }
                }
            }
            label_span = @max(label_span, caption_cols);
            const base_gap: usize = if (hor)
                @max(@min(crossing_edges + 3, 7), if (max_lbl > 0) max_lbl + 3 else 4)
            else
                @max(3, @min(crossing_edges + 2, 6));
            rank_gaps[rk] = base_gap + (if (mode == .spread) @as(usize, 2) else 0);
        } else {
            rank_gaps[rk] = @max(2, max_ports) + 4 + clearance;
        }
    };

    var scratch = std.heap.ArenaAllocator.init(ctx.scratch);
    defer scratch.deinit();
    const temp = scratch.allocator();
    const snug = compact or isolated or (nodes.len == 1 and edges.len == 0 and (!frames or !hor));
    var max_cross: usize = 0;
    const cross_pos = try a.alloc(usize, nodes.len);
    if (use_sugiyama) {
        try relaxCrossPositions(a, edges, rs, by_rank, last, hor, spacing, cross_pos);
        if (guided) |plan| {
            max_cross = try plan.place(temp, edges, cross_pos, extent, f);
            // Assign ports across the flow before scheduling turns.
            // Along the flow they are still relative to their boxes.
            for (rs, cross_pos) |*r, x| {
                if (hor) r.y = x else r.x = x;
            }
            try rankPorts(temp, rs, ports, edges, plan);
            try plan.space(a, edges, ports, rank_gaps, extent, max_cross, f);
        } else {
            for (0..nodes.len) |i| max_cross = @max(max_cross, cross_pos[i] + rs[i].across(hor));
        }
    } else {
        const across = try a.alloc(usize, last + 1);
        @memset(across, 0);
        for (rs) |r| {
            if (across[r.rank] != 0) across[r.rank] += spacing;
            across[r.rank] += r.across(hor);
        }
        max_cross = std.mem.max(usize, across);
        if (bands) |pair| if (!hor) {
            for (pair) |band| max_cross = @max(max_cross, c.width(band.title));
        };
        for (0..last + 1) |k| {
            var cur = (max_cross - across[k]) / 2;
            for (by_rank[k].items) |nid| {
                cross_pos[nid] = cur;
                cur += rs[nid].across(hor) + spacing;
            }
        }
    }

    const margin: usize = if (feedback) 4 else if (snug) (if (hor) 0 else max_cross % 2) else 1;
    const rim = if (guided != null) 0 else clearance + margin;
    var pos = rim;
    var base: usize = 0;
    for (0..last + 1) |l| {
        const k = if (f >= 2) last - l else l;
        for (by_rank[k].items) |nid| {
            const r = &rs[nid];
            const start = if (isolated) pos else pos + (extent[k] - r.along(hor)) / 2;
            const span = 1 + (std.mem.max(usize, &r.count) -| 1) * stride;
            const cr = rim + cross_pos[nid];
            const stagger: usize = @intFromBool(mode == .channel and (cr + (r.across(hor) - span) / 2) % 2 != k);
            r.x = if (hor) start else cr + stagger;
            r.y = if (hor) cr + stagger else start;
        }
        if (l == 0) base = pos + extent[k] + pad;
        if (l < last) {
            const gap_k = if (f >= 2) k - 1 else k;
            pos += extent[k] + rank_gaps[gap_k];
        } else {
            pos += extent[k];
        }
    }

    if (mode == .channel) {
        // The same channel problem is transposed in TD/BT. Pack lanes when
        // the constrained *travel* axis cannot hold the independent tracks.
        const travel = if (hor) ctx.cols else ctx.rows;
        const lane_count = try planTracks(temp, rs, ports, edges, hor, f >= 2, pos - rim + 2 * pad > travel);
        const saved = edges.len - lane_count;
        for (rs) |*r| {
            if ((r.rank == 1) != (f >= 2)) {
                if (hor) r.x -= saved else r.y -= saved;
            }
        }
        pos -= saved;
        if (pos - rim + 2 * pad > travel) return if (hor) error.TooWide else ctx.heightExceeded();
    }
    var w = if (hor) pos + rim else max_cross + 2 * rim;
    const h = if (hor) max_cross + 2 * rim else pos + rim;
    // With no constraints between nodes, a rank may wrap. Preserve the
    // normal alignment whenever it fits, including after the rim is cropped.
    if (all_edges.len == 0 and nodes.len > 1 and
        (w - 2 * rim > ctx.cols or h - 2 * rim > ctx.rows or h > ctx.limits.max_cells / w))
    {
        try ctx.work.candidate();
        var placement = try @import("panels.zig").arrange(ctx, rs, .{ .vertical = hor });
        for (rs, placement.origins) |*r, pt| {
            r.x = pt.x;
            r.y = pt.y;
        }
        try drawNodes(ctx, &placement.grid, nodes, rs, wrapped);
        return placement.grid;
    }
    if (guided) |plan| {
        if (w > ctx.cols or h > ctx.rows or w > ctx.limits.max_cells / h) return c.layout;
        for (ports, edges, plan.lanes) |*p, e, *lane| {
            lane.offsetTurns(rs[e.from], rs[e.to], extent, f);
            if (hor) {
                p.a.x += rs[e.from].x;
                p.b.x += rs[e.to].x;
            } else {
                p.a.y += rs[e.from].y;
                p.b.y += rs[e.to].y;
            }
        }
    } else if (sort_ports) {
        // The unused right rim is cropped before checking the display width.
        if (shortcuts) w = try spreadColumns(temp, rs, edges, w, @min(ctx.cols +| rim, ctx.limits.max_cells / h), label_span);
        try rankPorts(temp, rs, ports, edges, null);
    } else {
        for (edges, ports) |e, *p| {
            p.a = rs[e.from].port(p.d_out, stride);
            p.b = rs[e.to].port(p.d_in, stride);
        }
    }

    for (ports) |*p| {
        p.start = p.a.moved(p.d_out);
        p.end = p.b.moved(p.d_in);
        if (p.start.x >= w or p.start.y >= h or p.end.x >= w or p.end.y >= h) return c.layout;
    }
    const wires: []const Wire = if (mode == .channel) &.{} else blk: {
        var router = try Router.init(temp, w, h, ctx);
        for (rs) |r| for (r.y..r.y + r.h) |j| {
            @memset(router.block[j * w + r.x ..][0..r.w], true);
        };
        for (ports) |*p| {
            router.block[router.index(p.start)] = true;
            router.block[router.index(p.end)] = true;
            p.dist = absDiff(p.start.across(hor), p.end.across(hor));
        }
        try router.solve(temp, ports, edges, mode);
        if (shortcuts and max_ports > 1) {
            const branches = try temp.alloc(Router.Branch, max_ports);
            for (rs, 0..) |r, i| {
                if (r.count[f ^ 2] > 1) try router.mergeIncoming(rs, i, edges, ports, branches);
            }
        }
        break :blk router.wires;
    };

    var total = w;
    const rows = h;
    if (!hor and inline_text.len > 0) total = @max(total, ports[0].end.x + 1 + c.width(inline_text));
    var unbounded = ctx.*;
    unbounded.cols = std.math.maxInt(usize);
    var g = try Grid.init(&unbounded, total, rows);
    if (bands) |pair| {
        for (pair, 0..) |band, k| {
            const first = (k == 0) == (f < 2);
            const major = if (first) rim - pad else pos - extent[k] - pad;
            const cross = rim - pad;
            const along = extent[k] + 2 * pad;
            const across = max_cross + 2 * pad + 1; // include the one-cell port stagger
            const x = if (hor) major else cross;
            const y = if (hor) cross else major;
            const bw = if (hor) along else across;
            const bh = if (hor) across else along;
            g.owner = band.element;
            g.frame(x, y, bw, bh, .rect);
            // Put each title on a cap with no incoming or outgoing wires.
            const cap = if (hor or first) y else y + bh - 1;
            g.write(x + 1, cap, try c.fmt(a, " {s} ", .{band.title}), .title);
            g.markFrame(ctx, band.id, x, y, bw, bh);
        }
    }
    try drawNodes(ctx, &g, nodes, rs, wrapped);
    for (ports, edges) |p, e| {
        g.owner = e.element;
        if (e.tail.tip(p.d_out ^ 2)) |s| g.stroke(p.a.x, p.a.y, s, e.style) else g.put(p.a.x, p.a.y, joint(nodes[e.from].shape, p.d_out), .border);
        if (!compact and e.head == .none) g.put(p.b.x, p.b.y, joint(nodes[e.to].shape, p.d_in), .border);
        if (e.from == e.to) {
            const origin = if (e.reversed) p.end else p.a;
            g.at(origin.x, origin.y).path_origin = true;
        }
    }
    if (mode == .channel) {
        const channels = Channel{ .grid = &g, .hor = hor, .gates = bands != null };
        try channels.draw(ports, edges, base, ctx.work);
    }
    for (wires, 0..) |wire, i| if (wire.mask != 0) {
        g.stroke(i % w, i / w, wire.glyph(), wire.style);
        g.at(i % w, i / w).owners = wire.participants;
    };
    const inlined = try a.alloc(bool, edges.len);
    @memset(inlined, false);
    if (inline_text.len > 0) {
        const p = ports[0];
        g.owner = edges[0].element;
        if (hor) g.caption(p.start.x + 1, p.start.y - 1, inline_text, edges[0].style) else g.caption(p.end.x + 1, p.end.y, inline_text, edges[0].style);
        inlined[0] = true;
    } else {
        for (ports, edges, inlined, 0..) |p, e, *placed, i| {
            g.owner = e.element;
            if (e.label.len == 0) continue;
            if (guided) |plan| {
                const lane = plan.lanes[i];
                if (lane.lines.len > 0) {
                    if (!lane.caption(&g, rs, extent, e)) return c.layout;
                    placed.* = true;
                    continue;
                }
            }
            // A straight branch loses its old arrow. Label it just before
            // the junction, never alongside another branch's shared trunk.
            const end = p.merge_stem orelse p.end;
            if (p.merge_stem != null and end.x == p.end.x) placed.* = paths.besidePort(&g, end.x, end.y, e);
            if (!placed.*) placed.* = paths.place(&g, wires, w, p.segs, e);
            if (!placed.* and !hor and (mode == .normal or guided != null)) {
                placed.* = paths.besidePort(&g, end.x, end.y, e) or paths.besidePort(&g, p.start.x, p.start.y, e);
            }
            if (guided != null and !placed.*) return c.layout;
        }
    }
    return finishPaths(ctx, g, nodes, edges, inlined, mode == .channel);
}
