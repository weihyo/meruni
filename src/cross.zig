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
// Resolve cross-scope references before drawing frames. Layout uses per-scope
// 2D topological ranking, barycenter ordering, geometric port face selection,
// cross-axis alignment, bend-minimizing fenced routing, and inline edge labels
// (falling back to bottom legends when a label cannot fit without collision).
const rt = @import("route.zig");
const paths = @import("paths.zig");
const Point = rt.Point;
const Rect = rt.Rect;
const Scope = rt.Scope;

const Item = struct {
    element: c.Id = .none,
    parent: usize,
    order: usize,
    id: Str,
    title: Str,
    note: Str = "",
    wrapped: []const Str = &.{},
    notes: []const Str = &.{},
    shape: c.Shape = .rect,
    declared: bool = false,
    children: c.List(usize) = .empty,
    rank: usize = 0,
    max_rank: usize = 0,
    rect: Rect = .{},
    pad: [4]usize = .{ 1, 1, 1, 1 }, // right, bottom, left, top
    title_inside: bool = false,
    shared_out: [4]bool = @splat(false),
    shared_in: [4]bool = @splat(false),
    shared_pt: [4]?Point = @splat(null),
    lane: usize = 0,
    tracks: usize = 0,
    port: usize = 1,
};

const Seg = paths.Segment;

const Edge = struct {
    src: rt.Edge,
    ends: [2]usize,
    dirs: [2]usize = .{ 0, 0 },
    ancestor: usize = 0,

    inlined: bool = false,
    segs: []const Seg = &.{},
    lane: usize = 0,
    contacts: [2]Point = undefined,
};

const Spacing = struct {
    pad_m: usize,
    pad_c: usize,
    major: usize,
    inner_major: usize,
    cross: usize,
};

fn byOrder(boxes: []Item, a: usize, b: usize) bool {
    return boxes[a].order < boxes[b].order;
}

fn byStatement(_: void, a: Edge, b: Edge) bool {
    return a.src.order < b.src.order;
}

fn axis(d: usize) u8 {
    return if (d % 2 == 0) 5 else 10;
}

fn flip(p: Point) Point {
    return .{ .x = p.y, .y = p.x };
}

fn pos(vert: bool, major: usize, cross: usize) Point {
    const p = Point{ .x = major, .y = cross };
    return if (vert) flip(p) else p;
}

fn put(g: *Grid, vert: bool, x: usize, y: usize, s: Str, role: c.Role) void {
    const p = pos(vert, x, y);
    g.put(p.x, p.y, s, role);
}

fn edgeCell(g: *Grid, vert: bool, x: usize, y: usize, bytes: Str, style: ?u32) void {
    const pt = pos(vert, x, y);
    g.stroke(pt.x, pt.y, bytes, style);
}

const LocalEdge = struct { from: usize, to: usize, raw_from_child: usize = 0, raw_to_child: usize = 0, raw_from: usize = 0, raw_to: usize = 0 };

const Plan = struct {
    boxes: []Item,
    scopes: []const Scope,
    all_edges: []Edge,
    edges: []Edge,

    fn ancestor(p: Plan, which: usize, child: usize) bool {
        var k = child;
        while (k != which) {
            if (k == 0) return false;
            k = p.boxes[k].parent;
        }
        return true;
    }

    fn common(p: Plan, left: usize, right: usize) usize {
        var v = left;
        while (!p.ancestor(v, right)) v = p.boxes[v].parent;
        return v;
    }

    fn directChild(p: Plan, scope: usize, node: usize) ?usize {
        if (node == scope) return null;
        var k = node;
        while (p.boxes[k].parent != scope) {
            if (k == 0) return null;
            k = p.boxes[k].parent;
        }
        return k;
    }

    fn direction(p: Plan, i: usize) usize {
        return @backingInt(p.scopes[i].dir);
    }

    fn vertical(p: Plan, i: usize) bool {
        return p.direction(i) % 2 != 0;
    }

    fn setup(ctx: *Ctx, scopes: []const Scope, state: bool) !Plan {
        const a = ctx.a;
        var boxes: c.List(Item) = .empty;
        var all_edges: c.List(Edge) = .empty;
        for (scopes, 0..) |s, i| {
            if (i > 0 and s.id.len > 0) for (scopes[1..i]) |old| {
                if (eq(old.id, s.id)) return c.layout;
            };
            try boxes.append(a, .{ .element = s.element, .parent = s.parent, .order = s.order * 64, .id = s.id, .title = s.title });
        }
        for (scopes, 0..) |s, i| {
            const map = try a.alloc(usize, s.graph.nodes.items.len);
            for (s.graph.nodes.items, 0..) |n, k| {
                const decl = n.explicit or n.declared;
                const item = Item{
                    .element = n.element,
                    .id = n.id,
                    .title = n.name,
                    .note = n.note,
                    .order = n.order * 64 + k,
                    .parent = i,
                    .declared = decl,
                    .shape = n.shape,
                };
                for (boxes.items[1..], 1..) |*old, v| {
                    if (old.element != n.element) continue;
                    map[k] = v;
                    if (v < scopes.len) {
                        if (!state and n.explicit) return bad;
                        if (n.note.len != 0) old.note = n.note;
                        break;
                    }
                    if (decl and old.declared) return c.layout;
                    if (decl or (!old.declared and (state or item.order < old.order))) {
                        const prev_note = old.note;
                        old.* = item;
                        if (prev_note.len > 0 and old.note.len == 0) old.note = prev_note;
                    } else if (old.note.len == 0 and item.note.len > 0) {
                        old.note = item.note;
                    }
                    break;
                } else {
                    if (boxes.items.len - scopes.len >= ctx.limits.max_nodes) return error.LimitNodes;
                    map[k] = boxes.items.len;
                    try boxes.append(a, item);
                }
            }
            for (s.graph.edges.items) |edge| {
                if (all_edges.items.len >= ctx.limits.max_edges) return error.LimitEdges;
                var src = edge;
                if (state) {
                    var end = i + 1;
                    while (end < scopes.len and scopes[end].parent >= i) end += 1;
                    src.order = end * scopes.len + scopes.len - i;
                }
                try all_edges.append(a, .{ .src = src, .ends = .{ map[edge.from], map[edge.to] } });
            }
        }
        std.mem.sort(Edge, all_edges.items, {}, byStatement);

        var visible_edges: c.List(Edge) = .empty;
        for (all_edges.items) |e| {
            if (e.src.line != .invisible) try visible_edges.append(a, e);
        }

        for (boxes.items, 0..) |*b, i| {
            if (i >= scopes.len) b.wrapped = try c.wrapLines(a, b.title, 28);
            if (b.note.len > 0) b.notes = try c.wrapLines(a, b.note, 28);
        }

        var p = Plan{
            .boxes = boxes.items,
            .scopes = scopes,
            .all_edges = all_edges.items,
            .edges = visible_edges.items,
        };
        for (p.boxes[1..], 1..) |b, i| try p.boxes[b.parent].children.append(a, i);
        for (p.boxes[1..scopes.len]) |b| if (b.children.items.len == 0) return c.layout;
        for (p.boxes[0..scopes.len]) |b| {
            std.mem.sort(usize, b.children.items, p.boxes, byOrder);
        }
        for (p.all_edges) |*e| {
            const u = p.boxes[e.ends[0]];
            const v = p.boxes[e.ends[1]];
            e.ancestor = p.common(u.parent, v.parent);
        }
        for (p.edges) |*e| {
            const u = p.boxes[e.ends[0]];
            const v = p.boxes[e.ends[1]];
            e.ancestor = p.common(u.parent, v.parent);
            p.boxes[e.ancestor].tracks += 1;
        }
        try p.assignRanks(a);
        return p;
    }

    fn subFraction(p: Plan, container: usize, descendant: usize) usize {
        if (container >= p.scopes.len or descendant == container) return 50;
        const dc = p.directChild(container, descendant) orelse return 50;
        const rk = p.boxes[dc].rank;
        var idx: usize = 0;
        var total: usize = 0;
        for (p.boxes[container].children.items) |ch| {
            if (p.boxes[ch].rank != rk) continue;
            if (ch == dc) idx = total;
            total += 1;
        }
        if (total <= 1) return 50;
        return (idx * 90) / (total - 1);
    }

    fn assignRanks(p: *Plan, a: c.Alloc) !void {
        const local_idx = try a.alloc(?usize, p.boxes.len);
        // Process inner scopes before outer scopes so outer barycenter can read
        // child positions inside nested subgraphs (e.g. aligning left/right children).
        var s = p.scopes.len;
        while (s > 0) {
            s -= 1;
            const children = p.boxes[s].children.items;
            if (children.len <= 1) {
                p.boxes[s].max_rank = 0;
                if (children.len == 1) p.boxes[children[0]].rank = 0;
                continue;
            }
            @memset(local_idx, null);
            for (children, 0..) |cid, idx| local_idx[cid] = idx;

            var local_edges: c.List(LocalEdge) = .empty;
            for (p.all_edges) |e| {
                if (e.ancestor != s) continue;
                const cu = p.directChild(s, e.ends[0]) orelse continue;
                const cv = p.directChild(s, e.ends[1]) orelse continue;
                if (cu == cv) continue;
                const lu = local_idx[cu] orelse continue;
                const lv = local_idx[cv] orelse continue;
                try local_edges.append(a, .{ .from = lu, .to = lv, .raw_from_child = cu, .raw_to_child = cv, .raw_from = e.ends[0], .raw_to = e.ends[1] });
            }

            const n = children.len;
            const ranks = try a.alloc(usize, n);
            var max_rk = try paths.assignRanks(a, local_edges.items, ranks, false);
            // An edge-free scope whose axis is perpendicular to its parent (e.g. a TD
            // data tier inside an LR architecture) stacks children along its own axis
            // so every member faces the parent's incoming/outgoing corridor directly.
            if (s > 0 and local_edges.items.len == 0 and p.vertical(s) != p.vertical(p.boxes[s].parent)) {
                for (ranks, 0..) |*rk, idx| rk.* = idx;
                max_rk = n - 1;
            }

            const reversed = p.direction(s) >= 2;
            p.boxes[s].max_rank = max_rk;
            for (children, 0..) |cid, idx| {
                p.boxes[cid].rank = if (reversed) max_rk - ranks[idx] else ranks[idx];
            }

            // Barycenter pass within each rank using sub-positions inside adjacent subgraphs.
            if (max_rk > 0 and local_edges.items.len > 1) {
                const pos_in_rank = try a.alloc(usize, n);
                const sums = try a.alloc(usize, n);
                const cnts = try a.alloc(usize, n);
                for (0..2) |_| {
                    for (0..max_rk + 1) |rk| {
                        var ord: usize = 0;
                        for (children) |cid| if (p.boxes[cid].rank == rk) {
                            pos_in_rank[local_idx[cid].?] = ord;
                            ord += 1;
                        };
                    }
                    @memset(sums, 0);
                    @memset(cnts, 0);
                    for (local_edges.items) |e| {
                        const lu = local_idx[e.raw_from_child] orelse continue;
                        const lv = local_idx[e.raw_to_child] orelse continue;
                        const ru = p.boxes[e.raw_from_child].rank;
                        const rv = p.boxes[e.raw_to_child].rank;
                        if (ru + 1 == rv) {
                            const sub = p.subFraction(e.raw_from_child, e.raw_from);
                            sums[lv] += pos_in_rank[lu] * 100 + sub;
                            cnts[lv] += 1;
                        } else if (rv + 1 == ru) {
                            const sub = p.subFraction(e.raw_to_child, e.raw_to);
                            sums[lu] += pos_in_rank[lv] * 100 + sub;
                            cnts[lu] += 1;
                        }
                    }
                    // Stable bubble/insertion sort strictly within each rank (never touches other ranks).
                    for (0..max_rk + 1) |rk| {
                        var rk_indices: c.List(usize) = .empty;
                        for (children, 0..) |cid, idx| {
                            if (p.boxes[cid].rank == rk) try rk_indices.append(a, idx);
                        }
                        const idxs = rk_indices.items;
                        if (idxs.len <= 1) continue;
                        for (1..idxs.len) |ii| {
                            var jj = ii;
                            while (jj > 0) : (jj -= 1) {
                                const a_cid = children[idxs[jj - 1]];
                                const b_cid = children[idxs[jj]];
                                const al = local_idx[a_cid].?;
                                const bl = local_idx[b_cid].?;
                                if (cnts[al] == 0 or cnts[bl] == 0) break;
                                if (sums[al] / cnts[al] <= sums[bl] / cnts[bl]) break;
                                children[idxs[jj - 1]] = b_cid;
                                children[idxs[jj]] = a_cid;
                            }
                        }
                    }
                    for (children, 0..) |cid, idx| local_idx[cid] = idx;
                }
            }
        }
        // Order children inside perpendicular edge-free scopes (e.g. a TD data tier
        // inside an LR graph) by the relative position of their external neighbors.
        for (1..p.scopes.len) |sc| {
            const children = p.boxes[sc].children.items;
            if (children.len <= 1 or p.vertical(sc) == p.vertical(p.boxes[sc].parent) or p.scopeHasInternalTraffic(sc)) continue;
            const scores = try a.alloc(usize, children.len);
            const counts = try a.alloc(usize, children.len);
            @memset(scores, 0);
            @memset(counts, 0);
            for (children, 0..) |cid, idx| {
                for (p.edges) |e| {
                    const other: ?usize = if (e.ends[0] == cid and !p.ancestor(sc, e.ends[1]))
                        e.ends[1]
                    else if (e.ends[1] == cid and !p.ancestor(sc, e.ends[0]))
                        e.ends[0]
                    else
                        null;
                    if (other) |o| {
                        const ob = p.boxes[o];
                        const os = ob.parent;
                        const denom = p.boxes[os].max_rank;
                        const frac: usize = if (denom == 0) 50 else (ob.rank * 100) / denom;
                        scores[idx] += frac;
                        counts[idx] += 1;
                    }
                }
            }
            const idxs = try a.alloc(usize, children.len);
            for (idxs, 0..) |*v, i| v.* = i;
            // Stable insertion sort by average external neighbor position.
            for (1..idxs.len) |ii| {
                var jj = ii;
                while (jj > 0) : (jj -= 1) {
                    const a_i = idxs[jj - 1];
                    const b_i = idxs[jj];
                    const av = if (counts[a_i] > 0) scores[a_i] / counts[a_i] else 50;
                    const bv = if (counts[b_i] > 0) scores[b_i] / counts[b_i] else 50;
                    if (av <= bv) break;
                    idxs[jj - 1] = b_i;
                    idxs[jj] = a_i;
                }
            }
            const sorted = try a.alloc(usize, children.len);
            for (idxs, 0..) |orig, pos_i| sorted[pos_i] = children[orig];
            @memcpy(children, sorted);
            const reversed = p.direction(sc) >= 2;
            const max_rk = children.len - 1;
            p.boxes[sc].max_rank = max_rk;
            for (children, 0..) |cid, pos_i| {
                p.boxes[cid].rank = if (reversed) max_rk - pos_i else pos_i;
            }
        }
    }

    fn leafSize(b: Item) [2]usize {
        const dim = c.measureLines(b.wrapped);
        var w = dim[0];
        var h = dim[1] + 2;
        if (b.notes.len > 0) {
            const nd = c.measureLines(b.notes);
            w = @max(w, nd[0]);
            h += 1 + nd[1];
        }
        return .{ w + 4, h };
    }

    fn scopeHasInternalTraffic(p: Plan, s: usize) bool {
        for (p.edges) |e| {
            if (e.ancestor == s) return true;
        }
        return false;
    }

    fn computeScopePads(p: Plan, sp: Spacing) void {
        p.boxes[0].pad = .{ 3, 3, 3, 3 };
        for (1..p.scopes.len) |s| {
            // Keep inert/edge-free faces at tight 1-cell padding so unrelated scopes
            // (like CLI or PluginPorts) never bloat when another scope needs side bypass lanes.
            if (p.scopeHasInternalTraffic(s)) {
                const vert = p.vertical(s);
                p.boxes[s].pad = if (vert)
                    .{ sp.pad_c, 1, sp.pad_c, 1 }
                else
                    .{ 1, sp.pad_c, 1, sp.pad_c };
            } else {
                p.boxes[s].pad = .{ 1, 1, 1, 1 };
            }
        }
        // Only reserve channel clearance (`pad_m >= 2`) on scope faces actually
        // crossed by inter-scope edges or used by internal feedback/same-rank routing.
        for (p.edges) |e| {
            const cross_scope = p.boxes[e.ends[0]].parent != p.boxes[e.ends[1]].parent;
            for (e.ends, e.dirs) |v, d| {
                const parent = p.boxes[v].parent;
                if (parent == 0) continue;
                const needs_parent_face = cross_scope or (d % 2 != p.direction(parent) % 2);
                if (needs_parent_face) p.boxes[parent].pad[d] = @max(p.boxes[parent].pad[d], sp.pad_m);
                var sc = parent;
                while (sc != e.ancestor and sc > 0) {
                    p.boxes[sc].pad[d] = @max(p.boxes[sc].pad[d], sp.pad_m);
                    sc = p.boxes[sc].parent;
                }
            }
        }
        for (p.boxes[1..p.scopes.len]) |*box| box.pad[3] += box.notes.len;
    }

    fn scopeCrossGap(p: Plan, i: usize, sp: Spacing) usize {
        if (i > 0 and !p.scopeHasInternalTraffic(i)) return @min(sp.cross, 2);
        return sp.cross;
    }

    fn scopeMajor(p: Plan, i: usize, sp: Spacing) usize {
        for (p.boxes[i].children.items) |ch| {
            if (ch < p.scopes.len) return sp.major;
        }
        return sp.inner_major;
    }

    fn measure2d(p: Plan, a: c.Alloc, i: usize, sp: Spacing) !void {
        const b = &p.boxes[i];
        const r = &b.rect;
        b.title_inside = false;
        if (i >= p.scopes.len) {
            const sz = leafSize(b.*);
            r.w = sz[0];
            r.h = sz[1];
        } else {
            const vert = p.vertical(i);
            const major_gap = p.scopeMajor(i, sp);
            const cross_gap = p.scopeCrossGap(i, sp);
            const num_ranks = b.max_rank + 1;
            const rank_major = try a.alloc(usize, num_ranks);
            @memset(rank_major, 0);
            const rank_cross = try a.alloc(usize, num_ranks);
            @memset(rank_cross, 0);
            for (b.children.items) |child| {
                try p.measure2d(a, child, sp);
                const cb = p.boxes[child];
                const cr = cb.rect;
                const rk = cb.rank;
                const cm = if (vert) cr.h else cr.w;
                const cc = if (vert) cr.w else cr.h;
                rank_major[rk] = @max(rank_major[rk], cm);
                if (rank_cross[rk] != 0) rank_cross[rk] += cross_gap;
                rank_cross[rk] += cc;
            }
            var total_major: usize = 0;
            var total_cross: usize = 0;
            for (0..num_ranks) |rk| {
                if (rk != 0) total_major += major_gap;
                total_major += rank_major[rk];
                total_cross = @max(total_cross, rank_cross[rk]);
            }
            const dim = pos(vert, total_major, total_cross);
            r.w = @max(dim.x + b.pad[2] + b.pad[0], if (i == 0) 0 else width(b.title) + 4);
            if (b.notes.len > 0) r.w = @max(r.w, c.measureLines(b.notes)[0] + 4);
            r.h = dim.y + b.pad[3] + b.pad[1];
        }
        r.w = @max(r.w, @max(r.count[1], r.count[3]) + 2);
        if (i > 0 and i < p.scopes.len and b.title.len > 0 and r.count[3] > 0) {
            const port_lo = (r.w - r.count[3]) / 2;
            if (port_lo < width(b.title) + 3) {
                b.title_inside = true;
                b.pad[3] += 1;
                r.h += 1;
            }
        }
        r.h = @max(r.h, @max(r.count[0], r.count[2]) + 2);
    }

    fn place2d(p: Plan, a: c.Alloc, i: usize, x: usize, y: usize, sp: Spacing) !void {
        const b = &p.boxes[i];
        b.rect.x = x;
        b.rect.y = y;
        if (i >= p.scopes.len) return;
        const vert = p.vertical(i);
        const major_gap = p.scopeMajor(i, sp);
        const cross_gap = p.scopeCrossGap(i, sp);
        const num_ranks = b.max_rank + 1;
        const rank_major = try a.alloc(usize, num_ranks);
        @memset(rank_major, 0);
        const rank_cross = try a.alloc(usize, num_ranks);
        @memset(rank_cross, 0);
        for (b.children.items) |child| {
            const cb = p.boxes[child];
            const cr = cb.rect;
            const rk = cb.rank;
            rank_major[rk] = @max(rank_major[rk], if (vert) cr.h else cr.w);
            if (rank_cross[rk] != 0) rank_cross[rk] += cross_gap;
            rank_cross[rk] += if (vert) cr.w else cr.h;
        }
        var total_cross: usize = 0;
        for (rank_cross) |cc| total_cross = @max(total_cross, cc);

        const inner_w = b.rect.w -| (b.pad[2] + b.pad[0]);
        const inner_h = b.rect.h -| (b.pad[3] + b.pad[1]);
        const cross_span = @max(total_cross, if (vert) inner_w else inner_h);

        var major_off: usize = 0;
        for (0..num_ranks) |rk| {
            var cross_off = (cross_span - rank_cross[rk]) / 2;
            for (b.children.items) |child| {
                const cb = p.boxes[child];
                if (cb.rank != rk) continue;
                const cr = cb.rect;
                const cm = if (vert) cr.h else cr.w;
                const cc = if (vert) cr.w else cr.h;
                const m_pos = major_off + (rank_major[rk] - cm) / 2;
                const cx = x + b.pad[2] + (if (vert) cross_off else m_pos);
                const cy = y + b.pad[3] + (if (vert) m_pos else cross_off);
                try p.place2d(a, child, cx, cy, sp);
                cross_off += cc + cross_gap;
            }
            major_off += rank_major[rk] + major_gap;
        }
    }

    fn shiftSubtree(p: Plan, i: usize, dx: isize, dy: isize) void {
        const b = &p.boxes[i];
        b.rect.x = @intCast(@as(isize, @intCast(b.rect.x)) + dx);
        b.rect.y = @intCast(@as(isize, @intCast(b.rect.y)) + dy);
        for (b.children.items) |ch| p.shiftSubtree(ch, dx, dy);
    }

    // Align single-item ranks (such as Start -> Parse or Finalize -> Finish)
    // along the cross axis to their connected neighbor so cross-scope lines run straight.
    fn alignNeighbors(p: Plan) void {
        for (0..2) |_| {
            for (0..p.scopes.len) |s| {
                const sb = p.boxes[s];
                const vert = p.vertical(s);
                const min_c = if (vert) sb.rect.x + sb.pad[2] else sb.rect.y + sb.pad[3];
                const max_c = if (vert) sb.rect.x + sb.rect.w -| sb.pad[0] else sb.rect.y + sb.rect.h -| sb.pad[1];
                for (0..sb.max_rank + 1) |rk| {
                    var only: ?usize = null;
                    var count: usize = 0;
                    for (sb.children.items) |ch| if (p.boxes[ch].rank == rk) {
                        only = ch;
                        count += 1;
                    };
                    if (count != 1) continue;
                    const ch = only.?;
                    // Only align leaf nodes (avoid moving whole nested subgraphs unpredictably).
                    if (ch < p.scopes.len) continue;
                    var sum_target: usize = 0;
                    var n_targets: usize = 0;
                    for (p.edges) |e| {
                        const other: ?usize = if (e.ends[0] == ch and (e.dirs[0] % 2 == @intFromBool(vert)))
                            e.ends[1]
                        else if (e.ends[1] == ch and (e.dirs[1] % 2 == @intFromBool(vert)))
                            e.ends[0]
                        else
                            null;
                        if (other) |o| {
                            const orct = p.boxes[o].rect;
                            const oc = if (vert) orct.x + (orct.w -| 1) / 2 else orct.y + (orct.h -| 1) / 2;
                            sum_target += oc;
                            n_targets += 1;
                        }
                    }
                    if (n_targets == 0) continue;
                    const target_center = sum_target / n_targets;
                    const cr = p.boxes[ch].rect;
                    const c_len = if (vert) cr.w else cr.h;
                    const half = (c_len - 1) / 2;
                    if (s == 0) {
                        const want_s: isize = @as(isize, @intCast(target_center)) - @as(isize, @intCast(half));
                        const min_s: isize = @intCast(min_c);
                        if (want_s < min_s) {
                            const push: isize = min_s - want_s;
                            for (p.boxes[0].children.items) |sib| {
                                if (sib != ch) p.shiftSubtree(sib, if (vert) push else 0, if (vert) 0 else push);
                            }
                            const delta: isize = min_s - @as(isize, @intCast(if (vert) cr.x else cr.y));
                            if (delta != 0) p.shiftSubtree(ch, if (vert) delta else 0, if (vert) 0 else delta);
                        } else {
                            const cur: isize = @intCast(if (vert) cr.x else cr.y);
                            const delta = want_s - cur;
                            if (delta != 0) p.shiftSubtree(ch, if (vert) delta else 0, if (vert) 0 else delta);
                        }
                    } else {
                        if (max_c < min_c + c_len) continue;
                        const desired = std.math.clamp(target_center -| half, min_c, max_c - c_len);
                        const cur = if (vert) cr.x else cr.y;
                        const delta: isize = @as(isize, @intCast(desired)) - @as(isize, @intCast(cur));
                        if (delta != 0) {
                            p.shiftSubtree(ch, if (vert) delta else 0, if (vert) 0 else delta);
                        }
                    }
                }
            }
        }
        // Expand root bounding box if root-level alignment extended beyond initial bounds.
        var max_x: usize = 0;
        var max_y: usize = 0;
        for (p.boxes[1..]) |b| {
            max_x = @max(max_x, b.rect.x + b.rect.w);
            max_y = @max(max_y, b.rect.y + b.rect.h);
        }
        p.boxes[0].rect.w = @max(p.boxes[0].rect.w, max_x + p.boxes[0].pad[0]);
        p.boxes[0].rect.h = @max(p.boxes[0].rect.h, max_y + p.boxes[0].pad[1]);
    }

    fn measureStraight(p: Plan, i: usize) void {
        const b = &p.boxes[i];
        const r = &b.rect;
        const vert = p.vertical(if (i < p.scopes.len) i else b.parent);
        if (i >= p.scopes.len) {
            const sz = leafSize(b.*);
            r.w = sz[0];
            r.h = sz[1];
        } else {
            const pad: usize = if (i == 0) 0 else 2;
            var major: usize = 0;
            var cross: usize = 0;
            for (b.children.items, 0..) |child, k| {
                p.measureStraight(child);
                const cr = p.boxes[child].rect;
                if (k != 0) major += 2;
                major += if (vert) cr.h else cr.w;
                cross = @max(cross, if (vert) cr.w else cr.h);
            }
            b.port = pad + major;
            b.lane = pad + cross + 1;
            major += r.count[if (vert) 0 else 1];
            cross += b.tracks * 2;
            const dim = pos(vert, major + pad * 2, cross + pad * 2);
            r.w = @max(dim.x, if (i == 0) 0 else width(b.title) + 4);
            r.h = dim.y;
        }
        r.w = @max(r.w, @max(r.count[1], r.count[3]) + 2);
        r.h = @max(r.h, @max(r.count[0], r.count[2]) + 2);
    }

    fn placeStraight(p: Plan, i: usize, x: usize, y: usize) void {
        const b = &p.boxes[i];
        b.rect.x = x;
        b.rect.y = y;
        if (i >= p.scopes.len) return;
        const vert = p.vertical(i);
        const pad: usize = if (i == 0) 0 else 2;
        b.lane += if (vert) x else y;
        var offset = pad;
        for (b.children.items) |v| {
            const at = pos(vert, offset, pad);
            p.placeStraight(v, x + at.x, y + at.y);
            const r = p.boxes[v].rect;
            offset += if (vert) r.h else r.w;
            offset += 2;
        }
    }

    fn draw(p: Plan, ctx: *Ctx) !Grid {
        const root = p.boxes[0].rect;
        var natural = ctx.*;
        natural.cols = std.math.maxInt(usize);
        var g = try Grid.init(&natural, root.w, root.h);
        for (p.boxes[1..], 1..) |b, i| {
            const r = b.rect;
            if (r.w < 3 or r.h < 3) return c.layout;
            g.owner = b.element;
            if (i >= p.scopes.len) g.claim(r.x, r.y, r.w, r.h);
            g.frame(r.x, r.y, r.w, r.h, b.shape);
            if (i < p.scopes.len) {
                const extra: usize = @intFromBool(b.title_inside);
                if (b.title.len > 0) {
                    g.write(r.x + 1, r.y + extra, try c.fmt(ctx.a, " {s} ", .{b.title}), .text);
                }
                g.markFrame(ctx, b.id, r.x, r.y, r.w, r.h);
                if (extra != 0) g.mark(ctx, b.id, r.x + 1, r.y + extra, width(b.title) + 2, 1);
                for (b.notes, 0..) |note, k| g.write(r.x + 2, r.y + 1 + extra + k, note, .edgeLabel);
            } else {
                if (b.notes.len > 0) {
                    const total_lines = b.wrapped.len + 1 + b.notes.len;
                    const top_y = r.y + (r.h - total_lines) / 2;
                    for (b.wrapped, 0..) |line, li| {
                        g.write(r.x + (r.w - width(line)) / 2, top_y + li, line, .text);
                    }
                    const div_y = top_y + b.wrapped.len;
                    g.put(r.x, div_y, "├", .border);
                    g.line(r.x + 1, r.x + r.w - 1, div_y, "─", .border);
                    g.put(r.x + r.w - 1, div_y, "┤", .border);
                    for (b.notes, 0..) |line, li| {
                        g.write(r.x + (r.w - width(line)) / 2, div_y + 1 + li, line, .edgeLabel);
                    }
                } else {
                    const top_y = r.y + (r.h + 1 - b.wrapped.len) / 2;
                    for (b.wrapped, 0..) |line, li| {
                        g.write(r.x + (r.w - width(line)) / 2, top_y + li, line, .text);
                    }
                }
                g.mark(ctx, b.id, r.x, r.y, r.w, r.h);
            }
        }
        return g;
    }

    fn labels(p: Plan, ctx: *Ctx, g: Grid) !Grid {
        var legends = paths.Legends{};
        for (p.edges) |e| if (!e.inlined) {
            try legends.add(ctx.a, e.src, p.boxes, e.ends, true);
        };
        return legends.finish(ctx, try g.crop(ctx.cols, true));
    }

    fn straight(p: Plan, ctx: *Ctx) !Grid {
        for (p.boxes) |*b| {
            b.rect = .{};
            b.title_inside = false;
            b.port = 1;
            b.lane = 0;
        }
        for (p.edges) |*e| e.inlined = false;
        for (p.boxes[0..p.scopes.len], 0..) |b, i| {
            std.mem.sort(usize, b.children.items, p.boxes, byOrder);
            if (p.direction(i) >= 2) std.mem.reverse(usize, b.children.items);
        }
        const vert = p.vertical(0);
        const d: usize = if (vert) 0 else 1;
        for (p.edges) |e| for (e.ends) |v| {
            p.boxes[v].rect.count[d] += 1;
        };
        p.measureStraight(0);
        p.placeStraight(0, 0, 0);
        var g = try p.draw(ctx);
        for (p.edges) |*e| {
            const scope = &p.boxes[e.ancestor];
            e.lane = scope.lane;
            scope.lane += 2;
            g.owner = e.src.element;
            const stroke = rt.Wire{ .mask = axis(d), .line = e.src.line };
            for (e.ends, 0..) |v, k| {
                const b = &p.boxes[v];
                const r = b.rect;
                const major = if (vert) r.y else r.x;
                const right = if (vert) r.x + r.w - 1 else r.y + r.h - 1;
                const left = major + b.port;
                b.port += 1;
                if (right >= e.lane) return c.layout;
                e.contacts[k] = .{ .x = left, .y = right };
                for (right + 1..e.lane) |j| edgeCell(&g, vert, left, j, stroke.glyph(), e.src.style);
            }
            const lo = @min(e.contacts[0].x, e.contacts[1].x);
            const hi = @max(e.contacts[0].x, e.contacts[1].x);
            if (hi == lo) return c.layout;
            const stem = rt.Wire{ .mask = axis(d ^ 1), .line = e.src.line };
            for (lo + 1..hi) |j| edgeCell(&g, vert, j, e.lane, stem.glyph(), e.src.style);
            edgeCell(&g, vert, lo, e.lane, (rt.Wire{ .mask = if (vert) 6 else 9, .line = e.src.line }).glyph(), e.src.style);
            edgeCell(&g, vert, hi, e.lane, (rt.Wire{ .mask = 12, .line = e.src.line }).glyph(), e.src.style);
        }
        for (p.edges) |e| {
            g.owner = e.src.element;
            const lo = @min(e.contacts[0].x, e.contacts[1].x);
            const hi = @max(e.contacts[0].x, e.contacts[1].x);
            for (p.edges) |other| for (other.contacts) |pt| {
                if (lo < pt.x and pt.x < hi and pt.y < e.lane and e.lane < other.lane) {
                    const at = pos(vert, pt.x, e.lane);
                    g.stroke(at.x, at.y, "╪", null);
                    g.at(at.x, at.y).owners = .{ .first = e.src.element, .second = other.src.element };
                }
            };
        }
        for (p.edges) |e| for (e.contacts, e.ends, 0..) |pt, v, k| {
            g.owner = e.src.element;
            var scope = p.boxes[v].parent;
            while (scope != e.ancestor) {
                const r = p.boxes[scope].rect;
                put(&g, vert, pt.x, if (vert) r.x + r.w - 1 else r.y + r.h - 1, "╪", .border);
                scope = p.boxes[scope].parent;
            }
            const head = if (k == 0) e.src.tail else e.src.head;
            if (head == .none) put(&g, vert, pt.x, pt.y, rt.joint(p.boxes[v].shape, d), .border);
            if (head.tip(d ^ 2)) |tip| edgeCell(&g, vert, pt.x, pt.y + 1, tip, e.src.style);
            if (e.ends[0] == e.ends[1] and k == @intFromBool(e.src.reversed)) {
                const origin = pos(vert, pt.x, pt.y + @intFromBool(head != .none));
                g.at(origin.x, origin.y).path_origin = true;
            }
        };
        return p.labels(ctx, g);
    }
};

// Dispatch only uniform two-rank products. For smaller products the shared
// gates of the fenced router usually make a much shorter picture.
fn channels(p: Plan, ctx: *Ctx) c.Err!?Grid {
    if (p.scopes.len != 3 or p.edges.len < 36 or p.all_edges.len != p.edges.len) return null;
    const dir = p.scopes[0].dir;
    for (p.scopes[1..]) |s| if (s.parent != 0 or s.dir != dir) return null;
    const from = p.boxes[p.edges[0].ends[0]].parent;
    const to = p.boxes[p.edges[0].ends[1]].parent;
    if (from == 0 or to == 0 or from == to) return null;
    for (p.edges) |e| {
        if (e.ends[0] < 3 or e.ends[1] < 3 or p.boxes[e.ends[0]].parent != from or p.boxes[e.ends[1]].parent != to) return null;
    }
    var graph = rt.Graph{};
    for (p.boxes[3..]) |box| {
        if (box.parent == 0 or box.notes.len != 0) return null;
        try graph.nodes.append(ctx.a, .{ .element = box.element, .id = box.id, .name = box.title, .shape = box.shape });
    }
    for (p.edges) |e| {
        var link = e.src;
        link.from = e.ends[0] - 3;
        link.to = e.ends[1] - 3;
        try graph.edges.append(ctx.a, link);
    }
    return rt.groupedChannels(ctx, graph, dir, .{
        .{ .element = p.boxes[from].element, .id = p.boxes[from].id, .title = p.boxes[from].title },
        .{ .element = p.boxes[to].element, .id = p.boxes[to].id, .title = p.boxes[to].title },
    });
}

pub fn render(ctx: *Ctx, scopes: []const Scope, state: bool) c.Err!Grid {
    // No placement can be narrower than its labelled frame. Reject before
    // allocating the ranker and routing planes, even for a dense product.
    if (ctx.cols < 3) return error.TooWide;
    for (scopes[1..]) |scope| if (width(scope.title) + 4 > ctx.cols) return error.TooWide;
    const p = try Plan.setup(ctx, scopes, state);
    if (!state) {
        const fast = channels(p, ctx) catch |err| switch (err) {
            error.TooWide, error.LayoutUnsupported, error.ResourceLimit => null,
            else => return err,
        };
        if (fast) |art| return art;
    }
    return layout(p, ctx) catch |err| {
        if (err != error.TooWide) return err;
        return reflow(p, ctx);
    };
}

fn reflow(p: Plan, ctx: *Ctx) c.Err!Grid {
    const Fold = struct {
        box: *Item,
        lines: []const Str,
        saved: usize,
        fn more(_: void, x: @This(), y: @This()) bool {
            return x.saved * (y.lines.len - 1) > y.saved * (x.lines.len - 1);
        }
    };
    var choices: c.List(Fold) = .empty;
    for (p.boxes[p.scopes.len..]) |*b| {
        const col = c.wordWidth(b.title) orelse continue;
        const lines = try c.wrapLines(ctx.a, b.title, col);
        if (lines.len < 2) continue;
        try choices.append(ctx.a, .{ .box = b, .lines = lines, .saved = width(b.title) - col });
    }
    if (choices.items.len == 0) return error.TooWide;
    // Rank by columns saved per extra row. Keep document order on ties.
    std.mem.sort(Fold, choices.items, {}, Fold.more);
    const first = (choices.items.len + 1) / 2;
    try ctx.work.candidate();
    for (choices.items[0..first]) |fold| fold.box.wrapped = fold.lines;
    return layout(p, ctx) catch |err| {
        if (err != error.TooWide or first == choices.items.len) return err;
        try ctx.work.candidate();
        for (choices.items[first..]) |fold| fold.box.wrapped = fold.lines;
        return layout(p, ctx);
    };
}

/// When two vertical groups are joined by independent chains, put each
/// connected component in its own row. Align the two bridge ports and retain
/// each group's direction. Branches, cycles and extra nodes use the usual
/// ranker. Geometry is the only special case: gates and paths use Fence.
fn chainRows(p: Plan, ctx: *Ctx) c.Err!?Grid {
    if (p.scopes.len != 3 or p.vertical(0) or p.boxes[0].tracks < 2 or p.edges.len != p.all_edges.len) return null;
    for (p.scopes[1..], 1..) |s, k| if (s.parent != 0 or !p.vertical(k) or p.boxes[k].notes.len != 0) return null;
    var temp = std.heap.ArenaAllocator.init(ctx.scratch);
    defer temp.deinit();
    const a = temp.allocator();
    const neighbors = try a.alloc([2]?usize, p.boxes.len);
    @memset(neighbors, .{ null, null });
    var source_group: usize = 0;
    for (p.edges) |e| {
        const u, const v = e.ends;
        if (u < 3 or v < 3 or neighbors[u][1] != null or neighbors[v][0] != null) return null;
        neighbors[u][1] = v;
        neighbors[v][0] = u;
        const src = p.boxes[u].parent;
        const dst = p.boxes[v].parent;
        if (src == 0 or dst == 0) return null;
        if (src == dst) continue;
        if (source_group != 0 and source_group != src) return null;
        source_group = src;
    }
    if (source_group == 0) return null;
    const left = if (p.direction(0) == 0) source_group else 3 - source_group;
    var widths = [_]usize{ 0, width(p.boxes[1].title) + 4, width(p.boxes[2].title) + 4 };
    for (p.boxes[3..]) |*b| {
        if (b.parent == 0) return null;
        const w, const h = Plan.leafSize(b.*);
        b.rect = .{ .w = w, .h = h };
        widths[b.parent] = @max(widths[b.parent], w + 4);
    }
    const w = widths[1] + widths[2] + 3;
    if (w > ctx.cols) return null;
    var visited: usize = 0;
    // A free row on the left need not wait for a longer chain on the right.
    var free = [_]usize{ 2, 2 };
    for (p.edges) |bridge| {
        if (bridge.ancestor != 0) continue;
        var above = [_]usize{ 0, 0 };
        var below = [_]usize{ 0, 0 };
        for (bridge.ends, 0..) |start, side| {
            const up = (p.direction(p.boxes[start].parent) == 1) == (side == 0);
            var distance: usize = 0;
            var next: ?usize = start;
            while (next) |i| {
                visited += 1;
                if (visited > p.boxes.len - 3) return null;
                const b = &p.boxes[i];
                const r = &b.rect;
                // Measure distances from the center of the bridge port.
                if (i == start) {
                    above[side] = (r.h - 1) / 2;
                    below[side] = r.h / 2;
                    distance = if (up) above[side] else below[side];
                } else {
                    distance += 2 + r.h;
                    if (up) above[side] = distance else below[side] = distance;
                }
                r.y = if (i == start) 0 else if (up) distance else distance + 1 - r.h;
                const x = if (b.parent == left) 0 else widths[left] + 3;
                r.x = x + (widths[b.parent] - r.w + 1) / 2;
                next = neighbors[i][side];
            }
        }
        const center = @max(free[0] + above[0], free[1] + above[1]);
        for (bridge.ends, 0..) |start, side| {
            free[side] = center + below[side] + 2;
            const up = (p.direction(p.boxes[start].parent) == 1) == (side == 0);
            var next: ?usize = start;
            while (next) |i| {
                const r = &p.boxes[i].rect;
                r.y = if (i == start) center - (r.h - 1) / 2 else if (up) center - r.y else center + r.y;
                next = neighbors[i][side];
            }
        }
    }
    if (visited != p.boxes.len - 3) return null;
    const h = @max(free[0], free[1]) + 1;
    p.boxes[0].rect = .{ .w = w, .h = h };
    for (1..3) |k| p.boxes[k].rect = .{ .x = if (k == left) 0 else widths[left] + 3, .w = widths[k], .h = h };
    assignEdgeDirs(p, .{ .shared = false });
    var mfence = Fence.init(a, p, ctx) catch |err| if (err == c.limit) return null else return err;
    defer for (p.edges) |*e| {
        e.segs = &.{};
    };
    mfence.solve(p, a) catch |err| if (err == c.layout) return null else return err;
    return try drawFenced(p, ctx, mfence);
}

// Short transitions may consist entirely of ports and frame gates.
// A label can sit beside a private port, but never on a shared trunk.
fn besideWire(g: *Grid, f: Fence, e: Edge, tw: usize, left: usize, right: usize) bool {
    for ([_]usize{ 1, 0 }) |k| {
        if (e.dirs[k] % 2 == 0) continue;
        const pt = e.contacts[k].moved(e.dirs[k]);
        if (f.wire[pt.y * f.w + pt.x].owner != e.src.element) continue;
        if (paths.besideWithin(g, pt.x, pt.y, e.src, tw, left, right)) return true;
    }
    for (e.segs) |seg| {
        if (seg.hor) continue;
        const mid = (seg.lo + seg.hi) / 2;
        for (0..seg.hi - seg.lo + 1) |i| {
            const y = if (i % 2 == 0) mid - i / 2 else mid + (i + 1) / 2;
            if (f.wire[y * f.w + seg.fixed].owner != e.src.element) continue;
            if (paths.besideWithin(g, seg.fixed, y, e.src, tw, left, right)) return true;
        }
    }
    return false;
}

fn drawFenced(p: Plan, ctx: *Ctx, f: Fence) !Grid {
    var g = try p.draw(ctx);
    for (f.wire, f.zones, 0..) |wire, zone, i| {
        if (wire.mask == 0) continue;
        g.owner = wire.participants.first;
        const boundary = zone.normal != 0;
        if (boundary) {
            g.put(i % f.w, i / f.w, "╪", .border);
        } else {
            const owner = f.owners[i];
            const shared = !owner.mixed_line and !owner.exclusive and (owner.src != Owner.multi or owner.dst != Owner.multi);

            g.stroke(i % f.w, i / f.w, if (wire.mask == 15 and shared) "┼" else wire.glyph(), wire.style);
        }
        g.at(i % f.w, i / f.w).owners = wire.participants;
    }
    for (p.edges) |e| for (e.contacts, e.ends, e.dirs, 0..) |pt, v, d, k| {
        const head = if (k == 0) e.src.tail else e.src.head;
        if (e.ends[0] == e.ends[1] and k == @intFromBool(e.src.reversed)) {
            const origin = if (head == .none) pt else pt.moved(d);
            g.at(origin.x, origin.y).path_origin = true;
        }
        if (head != .none) continue;
        const b = p.boxes[v];
        const gate = g.at(pt.x, pt.y);
        if (gate.owners.first == b.element) {
            g.owner = e.src.element;
            g.put(pt.x, pt.y, rt.joint(b.shape, d), .border);
        } else {
            // Several paths can leave the same contact. The last routed
            // branch does not own the whole port.
            try gate.owners.add(ctx.work.a, e.src.element);
        }
    };
    for (p.edges) |*e| {
        g.owner = e.src.element;
        e.inlined = paths.place(&g, f.wire, f.w, e.segs, e.src);
    }
    // The router works in an oversized grid. Do not turn unused margins
    // into required columns unless we have a narrower fallback.
    var left: usize = 0;
    var right = g.w;
    var measured = f.captions;
    for (p.edges) |*e| {
        if (e.inlined) continue;
        const tw = paths.inlineWidth(e.src.label);
        if (tw == 0) continue;
        if (!measured) {
            left = g.w;
            right = 0;
            for (g.cells, 0..) |cell, at| {
                if (cell.role == .none) continue;
                left = @min(left, at % g.w);
                right = @max(right, at % g.w + 1);
            }
            measured = true;
        }
        g.owner = e.src.element;
        e.inlined = besideWire(&g, f, e.*, tw, left, right);
    }
    return p.labels(ctx, g);
}

fn layout(p: Plan, ctx: *Ctx) c.Err!Grid {
    if (try chainRows(p, ctx)) |art| return art;
    return fenced(p, ctx) catch |err| {
        if (err != c.layout) return err;
        for (1..p.scopes.len) |i| {
            if (p.vertical(i) != p.vertical(0) or p.boxes[i].notes.len != 0) return c.layout;
        }
        try ctx.work.candidate();
        return p.straight(ctx);
    };
}

const Owner = struct {
    // 0 = none, 1.. = node_id + 1, multi = shared across multiple endpoints (prevents M:N ambiguity)
    src: u32 = 0,
    dst: u32 = 0,
    line: ?rt.Line = null,
    mixed_line: bool = false,
    exclusive: bool = false,
    const multi: u32 = std.math.maxInt(u32);

    fn tag(id: usize) u32 {
        return @intCast(id + 1);
    }

    fn canShareSrc(o: Owner, s: usize) bool {
        return !o.mixed_line and !o.exclusive and o.src == tag(s);
    }

    fn canShareDst(o: Owner, t: usize) bool {
        return !o.mixed_line and !o.exclusive and o.dst == tag(t);
    }

    fn record(o: *Owner, s: usize, t: usize, line: rt.Line, exclusive: bool) void {
        const st = tag(s);
        const dt = tag(t);
        if (o.src == 0) o.src = st else if (o.src != st) o.src = multi;
        if (o.dst == 0) o.dst = dt else if (o.dst != dt) o.dst = multi;
        if (o.line == null) o.line = line else if (o.line.? != line) o.mixed_line = true;
        if (exclusive) o.exclusive = true;
    }
};

const Zone = struct {
    scope: usize = 0,
    normal: u8 = 0,
    reserved: bool = false,
    port_src: u32 = 0,
    port_dst: u32 = 0,
};

const Route = struct {
    start: usize,
    end: usize,
    rank: usize,
    src_id: usize,
    dst_id: usize,
    dst_scope: usize,
    // Only a gate from a scope to its immediate successor is legal.
    next: []?usize,
    fn less(routes: []Route, a: usize, b: usize) bool {
        return routes[a].rank > routes[b].rank;
    }
};

const Fence = struct {
    captions: bool = false,
    w: usize,
    h: usize,
    zones: []Zone,
    wire: []rt.Wire,
    owners: []Owner,
    parent: []u32,
    dist: []u32,
    touched: c.List(u32) = .empty,
    buckets: *[16]c.List(u32),
    work: *c.Work,

    fn init(a: c.Alloc, p: Plan, ctx: *Ctx) !Fence {
        const r = p.boxes[0].rect;
        const n = try ctx.checkCells(r.w, r.h);
        if (n > std.math.maxInt(u32) / 4) return c.limit;
        const buckets = try a.create([16]c.List(u32));
        buckets.* = @splat(.empty);
        const zones = try a.alloc(Zone, n);
        @memset(zones, .{});
        for (p.boxes[1..], 1..) |b, i| {
            const rect = b.rect;
            const tw = width(b.title);
            const extra: usize = @intFromBool(b.title_inside);
            for (0..rect.h) |y| for (0..rect.w) |x| {
                const side = x == 0 or x + 1 == rect.w;
                const cap = y == 0 or y + 1 == rect.h;
                // Subgraph title is embedded at y == extra, x in [1 .. tw + 3).
                const title_hit = i < p.scopes.len and b.title.len > 0 and y == extra and x >= 1 and x < tw + 3;
                const note_hit = i < p.scopes.len and y > extra and y <= extra + b.notes.len and
                    x >= 2 and x < 2 + width(b.notes[y - extra - 1]);
                const blocked = i >= p.scopes.len or (side and cap) or title_hit or note_hit;
                zones[(rect.y + y) * r.w + rect.x + x] = .{ .scope = i, .normal = if (blocked) 15 else if (side) 5 else if (cap) 10 else 0 };
            };
        }
        const owners = try a.alloc(Owner, n);

        const dist = try a.alloc(u32, n * 4);
        @memset(dist, std.math.maxInt(u32));
        return .{
            .w = r.w,
            .h = r.h,
            .buckets = buckets,
            .work = ctx.work,
            .zones = zones,
            .wire = try a.alloc(rt.Wire, n),
            .owners = owners,
            .parent = try a.alloc(u32, n * 4),
            .dist = dist,
        };
    }

    fn move(f: Fence, i: usize, d: usize) ?usize {
        const pt = (Point{ .x = i % f.w, .y = i / f.w }).moved(d);
        return if (pt.x < f.w and pt.y < f.h) pt.y * f.w + pt.x else null;
    }

    fn prepare(f: Fence, a: c.Alloc, p: Plan, e: *Edge) !Route {
        var ends: [2]usize = undefined;
        for (e.ends, 0..) |v, k| {
            const item = &p.boxes[v];
            const d = e.dirs[k];
            const is_shared = if (k == 0) item.shared_out[d] else item.shared_in[d];
            const pt = if (is_shared and item.shared_pt[d] != null)
                item.shared_pt[d].?
            else blk: {
                const allocated = item.rect.port(d, 1);
                if (is_shared) item.shared_pt[d] = allocated;
                break :blk allocated;
            };
            const cell = pt.y * f.w + pt.x;
            if (v < p.scopes.len and f.zones[cell].normal == 15) return c.layout;
            const out = f.move(cell, d) orelse return c.layout;
            const z = f.zones[out];
            const already_same_shared = is_shared and z.reserved and ((k == 0 and z.port_src == Owner.tag(v)) or (k == 1 and z.port_dst == Owner.tag(v)));
            if (z.normal != 0 or z.scope != item.parent) return c.layout;
            if (!already_same_shared and (z.reserved or f.zones[cell].reserved)) return c.layout;
            f.zones[out].reserved = true;
            f.zones[cell].reserved = true;
            if (is_shared) {
                if (k == 0) f.zones[out].port_src = Owner.tag(v) else f.zones[out].port_dst = Owner.tag(v);
            }
            ends[k] = out * 4 + (d ^ (k * 2));
            e.contacts[k] = pt;
        }
        const a_cell = ends[0] / 4;
        const b_cell = ends[1] / 4;
        const next_map = try a.alloc(?usize, p.scopes.len);
        @memset(next_map, null);
        var route = Route{
            .start = ends[0],
            .end = ends[1],
            .rank = diff(a_cell % f.w, b_cell % f.w) + diff(a_cell / f.w, b_cell / f.w),
            .src_id = e.ends[0],
            .dst_id = e.ends[1],
            .dst_scope = p.boxes[e.ends[1]].parent,
            .next = next_map,
        };
        var i = f.zones[a_cell].scope;
        while (i != e.ancestor) {
            const parent = p.boxes[i].parent;
            route.next[i] = parent;
            i = parent;
            route.rank += 65536;
        }
        i = f.zones[b_cell].scope;
        while (i != e.ancestor) {
            const parent = p.boxes[i].parent;
            route.next[parent] = i;
            i = parent;
            route.rank += 65536;
        }
        return route;
    }

    fn diff(x: usize, y: usize) usize {
        return @max(x, y) - @min(x, y);
    }

    fn heuristic(w: usize, cell: usize, end_x: usize, end_y: usize) u32 {
        return @intCast(diff(cell % w, end_x) + diff(cell / w, end_y));
    }

    // Bend-minimizing A* over 16-bucket Dial queue (0 <= delta_f <= 13 < 16) with
    // unambiguous shared fanout (same source) and fanin (same target inside target's scope) riding.
    fn search(f: *Fence, a: c.Alloc, route: Route, e: *Edge, invert: bool) !bool {
        const edge = e.src;
        const exclusive = edge.tail != .none or (f.captions and edge.label.len != 0);
        const shareable = !exclusive and edge.style == null;
        const inf = std.math.maxInt(u32);
        defer {
            for (f.touched.items) |st| f.dist[st] = inf;
            f.touched.clearRetainingCapacity();
        }
        const end_cell = route.end / 4;
        const end_x = end_cell % f.w;
        const end_y = end_cell / f.w;
        const start_h = heuristic(f.w, route.start / 4, end_x, end_y);

        var queue = paths.DialQueue{ .buckets = f.buckets, .work = f.work };
        queue.reset();
        queue.cur_cost = start_h;

        f.dist[route.start] = 0;
        try f.touched.append(a, @intCast(route.start));
        f.parent[route.start] = @intCast(route.start);
        try queue.push(a, start_h, @intCast(route.start));

        while (try queue.pop()) |popped| {
            const state: usize = popped;
            const i = state / 4;
            const cur_g = f.dist[state];
            if (cur_g + heuristic(f.w, i, end_x, end_y) < queue.cur_cost) continue;

            const prev = state % 4;
            if (state == route.end) {
                var runs = paths.Runs{};
                var cur = state;
                var out = prev;

                while (true) {
                    const at = cur / 4;
                    const back = cur % 4 ^ 2;
                    try f.wire[at].add(f.work.a, back, out, edge);
                    f.owners[at].record(route.src_id, route.dst_id, edge.line, exclusive);
                    if (edge.label.len != 0 and cur != route.start and cur != route.end and f.wire[at].mask == axis(out) and f.zones[at].normal == 0)
                        try runs.add(a, f.w, at, out % 2 == 0);

                    if (cur == route.start) {
                        f.wire[at].tip = edge.tail.oriented(back);
                        break;
                    }
                    const parent = f.parent[cur];
                    const gate = f.move(at, back) orelse return false;
                    if (gate != parent / 4) {
                        try f.wire[gate].add(f.work.a, back, cur % 4, edge);
                        f.owners[gate].record(route.src_id, route.dst_id, edge.line, exclusive);
                    }
                    out = cur % 4;
                    cur = parent;
                }
                e.segs = runs.list.items;
                f.wire[i].tip = edge.head.oriented(prev);
                return true;
            }
            const turn: usize = if (invert) 1 else 3;
            const scope = f.zones[i].scope;
            const can_branch_here = (i == route.start / 4 and edge.tail == .none) or
                (shareable and f.wire[i].style == null and f.wire[i].mask != 0 and f.wire[i].line == edge.line and f.wire[i].tip == null and f.zones[i].normal == 0 and
                    (f.owners[i].canShareSrc(route.src_id) or (scope == route.dst_scope and f.owners[i].canShareDst(route.dst_id))));
            const must_straight = (i == route.start / 4 and edge.tail != .none) or (f.wire[i].mask != 0 and !can_branch_here);

            for ([_]usize{ prev, (prev + turn) % 4, (prev + 4 - turn) % 4 }) |d| {
                if (must_straight and prev != d) continue;
                if (f.captions and e.dirs[0] == (e.dirs[1] ^ 2) and d == e.dirs[1]) continue;
                var at = f.move(i, d) orelse continue;
                const zone = f.zones[at];
                var step_cost: u32 = if (d == prev) 1 else 6;
                var crossed_gate = false;
                if (zone.normal == 0) {
                    if (zone.scope != scope) continue;
                } else {
                    if (zone.normal != axis(d) or zone.reserved or f.wire[at].mask != 0) continue;
                    at = f.move(at, d) orelse continue;
                    const other = f.zones[at];
                    if (other.normal != 0 or route.next[scope] != other.scope or (zone.scope != scope and zone.scope != other.scope)) continue;
                    step_cost += 1;
                    crossed_gate = true;
                }
                const next = at * 4 + d;
                const az = f.zones[at];
                if (az.reserved and next != route.end and !(az.port_src == Owner.tag(route.src_id) and at == route.start / 4)) continue;
                const wire = f.wire[at];
                if (wire.mask != 0) {
                    const compatible = shareable and !crossed_gate and wire.style == null and wire.line == edge.line;
                    const share_src = compatible and wire.tip == null and f.owners[at].canShareSrc(route.src_id);
                    const share_dst = compatible and az.scope == route.dst_scope and f.owners[at].canShareDst(route.dst_id) and (wire.tip == null or next == route.end);
                    if (share_src or share_dst) {
                        step_cost = if (d == prev) 1 else 2;
                    } else if (!f.captions and wire.tip == null and wire.mask == axis(d ^ 1)) {
                        step_cost += 4;
                    } else {
                        continue;
                    }
                }
                const ng = cur_g + step_cost;
                if (ng < f.dist[next]) {
                    if (f.dist[next] == inf) try f.touched.append(a, @intCast(next));
                    f.dist[next] = ng;
                    f.parent[next] = @intCast(state);
                    try queue.push(a, ng + heuristic(f.w, at, end_x, end_y), @intCast(next));
                }
            }
        }
        return false;
    }

    fn shorter(p: Plan, i: usize, j: usize) bool {
        return span(p, i) < span(p, j);
    }

    fn span(p: Plan, i: usize) usize {
        const u, const v = p.edges[i].ends;
        const from = p.boxes[u].rect;
        const to = p.boxes[v].rect;
        return diff(from.x, to.x) + diff(from.y, to.y);
    }

    fn solve(f: *Fence, p: Plan, a: c.Alloc) !void {
        const routes = try a.alloc(Route, p.edges.len);
        const order = try a.alloc(usize, p.edges.len);
        for (order, 0..) |*v, i| v.* = i;
        // Assign shorter paths the inner ports at both ends. Route
        // captioned paths first, before a shared trunk can block them.
        if (f.captions) std.mem.sort(usize, order, p, shorter);
        for (order) |i| routes[i] = try f.prepare(a, p, &p.edges[i]);
        if (f.captions) {
            @memset(f.wire, .{});
            @memset(f.owners, .{});
            for ([_]bool{ true, false }) |labeled| {
                for (p.edges, routes) |*e, route| {
                    if ((e.src.label.len != 0) != labeled) continue;
                    if (!try f.search(a, route, e, false)) return c.layout;
                }
            }
            return;
        }
        std.mem.sort(usize, order, routes, Route.less);
        const verified_ok = try a.alloc(bool, p.edges.len);
        @memset(verified_ok, false);
        outer: for (0..4) |k| {
            if (k != 0) try f.work.candidate();
            @memset(f.wire, .{});
            @memset(f.owners, .{});
            for (p.edges) |*e| e.segs = &.{};
            for (0..order.len) |j| {
                const i = switch (k) {
                    0 => j,
                    2 => order[order.len - 1 - j],
                    else => order[j],
                };
                if (!try f.search(a, routes[i], &p.edges[i], k >= 2)) {
                    if (j == 0) return c.layout;
                    // If this route is unreachable even on an empty canvas, skip remaining permutations.
                    if (k < 3 and !verified_ok[i]) {
                        @memset(f.wire, .{});
                        @memset(f.owners, .{});
                        if (!try f.search(a, routes[i], &p.edges[i], false)) return c.layout;
                        verified_ok[i] = true;
                    }
                    continue :outer;
                }
            }
            return;
        }
        return c.layout;
    }
};

const Routing = struct {
    geometric: bool = true,
    shared: bool = true,
    captions: bool = false,
};

fn assignEdgeDirs(p: Plan, mode: Routing) void {
    for (p.boxes) |*b| {
        b.rect.count = @splat(0);
        b.shared_out = @splat(false);
        b.shared_in = @splat(false);
        b.shared_pt = @splat(null);
    }
    for (p.edges) |*e| {
        const u = e.ends[0];
        const v = e.ends[1];
        const cu = p.directChild(e.ancestor, u);
        const cv = p.directChild(e.ancestor, v);
        const anc_dir = p.direction(e.ancestor);
        const anc_rev = anc_dir >= 2;
        const back = if (cu != null and cv != null and cu.? != cv.?) blk: {
            const ru = p.boxes[cu.?].rank;
            const rv = p.boxes[cv.?].rank;
            break :blk if (anc_rev) ru < rv else ru > rv;
        } else false;

        if (mode.geometric) {
            if (back) {
                const side_d: usize = if (anc_dir % 2 == 0) 1 else 0;
                e.dirs = .{ side_d, side_d };
            } else if (p.boxes[u].parent != p.boxes[v].parent) {
                e.dirs = .{ anc_dir, anc_dir ^ 2 };
            } else {
                const d = p.direction(p.boxes[u].parent);
                e.dirs = .{ d, d ^ 2 };
            }
        } else {
            for (e.ends, 0..) |node, k| {
                const b = &p.boxes[node];
                var d = p.direction(b.parent) ^ (k * 2);
                if (back and p.vertical(b.parent) == p.vertical(e.ancestor)) d ^= 2;
                e.dirs[k] = d;
            }
        }
    }

    // Independent ports do not need the per-face sharing analysis.
    if (!mode.shared) {
        for (p.edges) |edge| for (edge.ends, edge.dirs) |v, d| {
            p.boxes[v].rect.count[d] += 1;
        };
        return;
    }

    // Identify unambiguous single-source fanout and single-target fanin faces so
    // boxes keep uniform 3-row height and share one clean centered trunk/arrowhead.
    for (p.boxes, 0..) |*b, bi| {
        for (0..4) |d| {
            var n_out: usize = 0;
            var n_in: usize = 0;
            var out_ok = true;
            var in_ok = true;
            var out_line: ?rt.Line = null;
            var out_same_scope: ?bool = null;
            var in_line: ?rt.Line = null;
            var in_head: ?rt.Head = null;

            for (p.edges) |e| {
                if (e.ends[0] == bi and e.dirs[0] == d) {
                    n_out += 1;
                    if ((mode.captions and e.src.label.len != 0) or e.src.style != null or e.src.tail != .none) out_ok = false;
                    const goes_up = !p.ancestor(b.parent, p.boxes[e.ends[1]].parent);
                    if (out_line == null) {
                        out_line = e.src.line;
                        out_same_scope = !goes_up;
                    } else if (out_line.? != e.src.line or out_same_scope.? != !goes_up) {
                        out_ok = false;
                    }
                    // Allow fanout sharing when edges stay in b.parent or branch down into child scopes
                    // (each branch still enters child subgraphs through its own distinct ╪ gate).
                    if (goes_up) out_ok = false;
                }
                if (e.ends[1] == bi and e.dirs[1] == d) {
                    n_in += 1;
                    if (in_line == null) {
                        in_line = e.src.line;
                        in_head = e.src.head;
                    } else if (in_line.? != e.src.line or in_head.? != e.src.head) {
                        in_ok = false;
                    }
                    if (e.src.label.len != 0 or e.src.style != null or e.src.tail != .none) in_ok = false;
                }
            }

            if (n_out >= 2 and n_in == 0 and out_ok) {
                b.shared_out[d] = true;
                b.rect.count[d] = 1;
            } else if (n_in >= 2 and n_out == 0 and in_ok) {
                b.shared_in[d] = true;
                b.rect.count[d] = 1;
            } else {
                b.rect.count[d] = n_out + n_in;
            }
        }
    }
}

// Two rungs may differ only in padding that has no effect on this diagram.
// Store the complete inputs to Fence, not a hash that can suppress a feasible plan.
fn signature(a: c.Alloc, p: Plan) ![]const usize {
    var sig: c.List(usize) = .empty;
    try sig.ensureTotalCapacityPrecise(a, 12 * p.boxes.len + 2 * p.edges.len);
    for (p.boxes) |b| {
        sig.appendSliceAssumeCapacity(&.{ b.rect.x, b.rect.y, b.rect.w, b.rect.h });
        sig.appendSliceAssumeCapacity(&b.rect.count);
        for (0..4) |i| sig.appendAssumeCapacity(@as(usize, @intFromBool(b.shared_out[i])) * 2 + @intFromBool(b.shared_in[i]));
    }
    for (p.edges) |e| sig.appendSliceAssumeCapacity(&e.dirs);
    return sig.items;
}

const LabelStats = struct {
    missing: usize = 0,
    retry: bool = false,

    fn count(p: Plan) LabelStats {
        var stats = LabelStats{};
        for (p.edges) |e| {
            if (e.inlined or e.src.label.len == 0) continue;
            stats.missing += 1;
            if (paths.inlineWidth(e.src.label) != 0) stats.retry = true;
        }
        return stats;
    }
};

// Retry only the first routable spacing. A private caption must not cost
// a crossing, and an unplaceable label can still use the original legend.
fn captioned(p: Plan, ctx: *Ctx, a: c.Alloc, sp: Spacing, cfg: Routing) !Grid {
    try ctx.work.candidate();
    var mode = cfg;
    mode.captions = true;
    assignEdgeDirs(p, mode);
    for (p.boxes) |*b| b.rect.used = @splat(0);
    p.computeScopePads(sp);
    const extra = try a.alloc(usize, p.scopes.len);
    @memset(extra, 0);
    for (p.edges) |*e| {
        e.segs = &.{};
        const tw = paths.inlineWidth(e.src.label);
        if (tw == 0) continue;
        // Leave a blank column before a frame. For short local paths,
        // reserve only the deficit beside the port, not the full label.
        for (e.ends, e.dirs, e.contacts) |v, d, pt| {
            var scope = p.boxes[v].parent;
            if (d % 2 == 0) {
                if (!e.inlined and scope == 0) extra[0] = @max(extra[0], tw);
                continue;
            }
            if (scope != 0 and !e.inlined and scope == e.ancestor) {
                const r = p.boxes[scope].rect;
                const free = r.x + r.w - pt.x - 2;
                extra[scope] = @max(extra[scope], tw + 1 -| free);
            }
            while (scope != e.ancestor) {
                extra[scope] = @max(extra[scope], 1);
                scope = p.boxes[scope].parent;
            }
        }
    }
    for (p.boxes[0..p.scopes.len], extra) |*box, n| box.pad[0] += n;
    try p.measure2d(a, 0, sp);
    try p.place2d(a, 0, 0, 0, sp);
    p.alignNeighbors();
    var f = try Fence.init(a, p, ctx);
    f.captions = true;
    try f.solve(p, a);
    return drawFenced(p, ctx, f);
}

fn fenced(p: Plan, ctx: *Ctx) !Grid {
    const ladder = [_]Spacing{
        .{ .pad_m = 2, .pad_c = 1, .major = 2, .inner_major = 2, .cross = 1 },
        .{ .pad_m = 2, .pad_c = 1, .major = 3, .inner_major = 2, .cross = 1 },
        .{ .pad_m = 2, .pad_c = 1, .major = 3, .inner_major = 3, .cross = 1 },
        .{ .pad_m = 2, .pad_c = 1, .major = 4, .inner_major = 4, .cross = 1 },
        .{ .pad_m = 2, .pad_c = 2, .major = 2, .inner_major = 2, .cross = 1 },
        .{ .pad_m = 2, .pad_c = 2, .major = 3, .inner_major = 2, .cross = 2 },
        .{ .pad_m = 2, .pad_c = 3, .major = 3, .inner_major = 2, .cross = 2 },
        .{ .pad_m = 3, .pad_c = 2, .major = 3, .inner_major = 2, .cross = 2 },
        .{ .pad_m = 3, .pad_c = 3, .major = 3, .inner_major = 2, .cross = 2 },
        .{ .pad_m = 3, .pad_c = 3, .major = 4, .inner_major = 2, .cross = 2 },
        .{ .pad_m = 3, .pad_c = 3, .major = 5, .inner_major = 4, .cross = 3 },
        .{ .pad_m = 5, .pad_c = 4, .major = 7, .inner_major = 6, .cross = 4 },
    };
    var arena = std.heap.ArenaAllocator.init(ctx.scratch);
    defer arena.deinit();
    const a = arena.allocator();
    var failed: c.List([]const usize) = .empty;
    var attempted = false;
    for ([_]Routing{ .{}, .{ .shared = false }, .{ .geometric = false, .shared = false } }) |cfg| {
        assignEdgeDirs(p, cfg);
        next: for (ladder) |sp| {
            if (attempted) try ctx.work.candidate();
            attempted = true;
            // Grid cells and captions reference only output storage or source bytes.
            defer {
                for (p.edges) |*e| e.segs = &.{};
                _ = arena.reset(.retain_capacity);
            }
            for (p.boxes) |*b| {
                b.rect.used = @splat(0);
                b.shared_pt = @splat(null);
            }
            p.computeScopePads(sp);
            try p.measure2d(a, 0, sp);
            try p.place2d(a, 0, 0, 0, sp);
            p.alignNeighbors();
            const sig = try signature(a, p);
            for (failed.items) |prior| if (std.mem.eql(usize, sig, prior)) continue :next;
            var f = Fence.init(a, p, ctx) catch |err| if (err == c.limit) continue else return err;
            f.solve(p, a) catch |err| {
                if (err != c.layout) return err;
                try failed.append(ctx.a, try ctx.a.dupe(usize, sig));
                continue;
            };
            const base: ?Grid = drawFenced(p, ctx, f) catch |err| if (err == error.TooWide) null else return err;
            const stats = LabelStats.count(p);
            if (stats.retry and ctx.work.candidates > 0) {
                _ = arena.reset(.retain_capacity);
                const alternative: ?Grid = captioned(p, ctx, a, sp, cfg) catch |err| switch (err) {
                    error.TooWide, error.LayoutUnsupported, error.ResourceLimit => null,
                    else => return err,
                };
                if (alternative) |art| {
                    if (art.h <= ctx.rows and LabelStats.count(p).missing < stats.missing) return art;
                }
            }
            return base orelse error.TooWide;
        }
    }
    return c.layout;
}
