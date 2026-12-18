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
const rt = @import("route.zig");
const Scope = rt.Scope;
const Graph = rt.Graph;
const Dir = rt.Dir;
fn horizontal(dir: Dir) bool {
    return dir == .lr or dir == .rl;
}
fn reverse(dir: Dir) bool {
    return dir == .rl or dir == .bt;
}
fn resolve(ctx: *c.Parser, g: *Graph, s: Str, from: bool) c.Err!usize {
    const pseudo = eq(s, "[*]");
    const style = c.cut(s, ":::");
    const id: Str = if (pseudo) (if (from) "@start" else "@end") else if (style) |kv| kv[0] else s;
    if (!pseudo and !c.id(id)) return bad;
    if (style) |kv| try ctx.classes(id, kv[1]);
    if (g.index(id)) |i| {
        try ctx.index.reference(g.nodes.items[i].element, s);
        return i;
    }
    const element = try ctx.index.add(.node, id, s);
    return g.add(ctx.a, .{ .element = element, .id = id, .name = if (pseudo) "●" else id, .shape = .round }, ctx.limits.max_nodes);
}
// A class suffix belongs to the endpoint. Once the label begins, even
// another triple colon is literal text.
fn description(s: Str) ?[2]Str {
    var i: usize = 0;
    while (i < s.len) {
        if (starts(s[i..], ":::")) {
            i += 3;
        } else if (s[i] == ':') {
            return .{ trim(s[0..i]), trim(s[i + 1 ..]) };
        } else i += 1;
    }
    return null;
}
fn appendNote(a: c.Alloc, node: *rt.Node, text: Str) !void {
    const clean = try c.decode(a, text);
    if (width(clean) == 0) return bad;
    node.note = if (node.note.len == 0) clean else try c.fmt(a, "{s}\\n{s}", .{ node.note, clean });
}
pub fn parse(ctx: *c.Parser, lines: []const Str) c.Err![]const Scope {
    var scopes: c.List(Scope) = .empty;
    try scopes.append(ctx.a, .{ .dir = .td });
    var cur: usize = 0;
    var depth: usize = 0;
    var note_target: ?struct { scope: usize, node: usize } = null;
    for (lines, 0..) |s, order| {
        try ctx.locate(s);
        if (note_target) |nt| {
            if (c.ieq(s, "end note")) {
                if (scopes.items[nt.scope].graph.nodes.items[nt.node].note.len == 0) return bad;
                note_target = null;
                continue;
            }
            const target = &scopes.items[nt.scope].graph.nodes.items[nt.node];
            try ctx.index.reference(target.element, s);
            try appendNote(ctx.a, target, s);
            continue;
        }
        if (try ctx.directive(s, .state)) continue;
        const scope = &scopes.items[cur];
        const g = &scope.graph;
        g.order = order;
        if (starts(s, "direction ")) {
            scope.dir = try Dir.parse(trim(s[10..]));
            continue;
        }
        if (eq(s, "}")) {
            if (cur == 0 or g.nodes.items.len == 0) return bad;
            cur = scope.parent;
            depth -= 1;
            continue;
        }
        if (eq(s, "--")) {
            if (cur == 0 or g.nodes.items.len == 0) return bad;
            if (scopes.items.len - 1 >= ctx.limits.max_scopes) return error.LimitScopes;
            const next = Scope{ .element = scope.element, .parent = scope.parent, .dir = scope.dir, .id = scope.id, .title = scope.title, .order = order };
            cur = scopes.items.len;
            try scopes.append(ctx.a, next);
            continue;
        }
        const first_word, const first_rest = c.word(s);
        if (c.ieq(first_word, "note")) {
            const side, const after_side = c.word(first_rest);
            const of_kw, const after_of = c.word(after_side);
            if (!c.oneOf(side, "left right") or !c.ieq(of_kw, "of") or after_of.len == 0) return bad;
            if (c.cut(after_of, ":")) |parts| {
                if (parts[0].len == 0 or parts[1].len == 0) return bad;
                const idx = try resolve(ctx, g, parts[0], true);
                try ctx.index.reference(g.nodes.items[idx].element, s);
                try appendNote(ctx.a, &g.nodes.items[idx], parts[1]);
            } else {
                const idx = try resolve(ctx, g, after_of, true);
                note_target = .{ .scope = cur, .node = idx };
            }
            continue;
        }
        if (starts(s, "state ")) {
            const block = c.ends(s, "{");
            var decl = trim(s[6 .. s.len - @as(usize, @intFromBool(block))]);
            var alias: Str = "";
            if (starts(decl, "\"")) {
                alias = try c.token(&decl);
                if (!starts(decl, "as ") or alias.len == 0) return bad;
                decl = trim(decl[3..]);
            }
            const key, const annotation = c.word(decl);
            const i = try resolve(ctx, g, key, true);
            const node = &g.nodes.items[i];
            if (node.declared) {
                if (!block or alias.len != 0) return bad;
                // A preceding "Parent: description" names this composite.
                for (scopes.items[1..]) |child| if (child.parent == cur and eq(child.id, node.id)) return bad;
            }
            try ctx.index.reference(node.element, s);
            node.declared = true;
            node.explicit = true;
            if (alias.len > 0) {
                node.name = try c.label(ctx.a, alias);
                if (width(node.name) == 0) return bad;
            }
            if (eq(annotation, "<<choice>>")) node.shape = .diamond else if (annotation.len != 0 and !c.oneOf(annotation, "<<fork>> <<join>>")) return bad;
            if (block) {
                if (depth == 10) return error.StateDepth;
                depth += 1;
                if (node.shape == .diamond) return bad;
                if (scopes.items.len - 1 >= ctx.limits.max_scopes) return error.LimitScopes;
                const next = Scope{ .element = node.element, .parent = cur, .dir = scope.dir, .id = node.id, .title = node.name, .order = order };
                cur = scopes.items.len;
                try scopes.append(ctx.a, next);
            }
        } else if (c.cut(s, "-->")) |pair| {
            const right, const label = description(pair[1]) orelse [2]Str{ pair[1], "" };
            if (eq(pair[0], "[*]") and eq(right, "[*]")) return bad;
            if (right.len == 0) {
                ctx.missingEndpoint(s);
                return bad;
            }
            const u = try resolve(ctx, g, pair[0], true);
            const v = try resolve(ctx, g, right, false);
            if (ctx.edge_count >= ctx.limits.max_edges) return error.LimitEdges;
            const element = try ctx.index.edge(.relationship, s, .{ .ends = .{ g.nodes.items[u].element, g.nodes.items[v].element }, .marks = .{ "none", "arrow" } });
            const edge_label = try c.decode(ctx.a, label);
            if (edge_label.len != 0 and width(edge_label) == 0) return bad;
            try g.link(ctx.a, .{ .element = element, .id = ctx.edge_count, .from = u, .to = v, .label = edge_label }, ctx.limits.max_edges);
            ctx.edge_count += 1;
        } else if (description(s)) |parts| {
            if (parts[1].len == 0) return bad;
            const v = try resolve(ctx, g, parts[0], true);
            const n = &g.nodes.items[v];
            try ctx.index.reference(n.element, s);
            const desc = try c.decode(ctx.a, parts[1]);
            if (width(desc) == 0) return bad;
            n.name = if (eq(n.name, n.id)) desc else try c.fmt(ctx.a, "{s} {s}", .{ n.name, desc });
            n.declared = true;
            n.explicit = true;
        } else {
            const i = try resolve(ctx, g, s, true);
            g.nodes.items[i].declared = true;
        }
    }
    if (note_target != null or cur != 0 or scopes.items[0].graph.nodes.items.len == 0) return bad;
    for (scopes.items) |scope| {
        if (scope.graph.nodes.items.len > ctx.limits.max_nodes) return error.LimitNodes;
        for (scope.graph.nodes.items) |node| ctx.index.entries.items[node.element.index()].scope = scope.id;
        for (scope.graph.edges.items) |edge| ctx.index.entries.items[edge.element.index()].scope = scope.id;
    }
    if (scopes.items.len > 1) try bindScopes(ctx, scopes.items);
    return scopes.items;
}

/// Unqualified state references may point into a sibling or nested block.
/// Resolve these once. Pseudo-states and independently declared local names
/// are distinct even when their spelling is identical.
fn bindScopes(ctx: *c.Parser, scopes: []Scope) !void {
    const entries = ctx.index.entries.items;
    const ids = try ctx.a.alloc(c.Id, entries.len);
    for (entries, ids) |entry, *id| id.* = entry.id;
    var changed = false;
    for (scopes, 0..) |scope, i| for (scope.graph.nodes.items) |node| {
        if (node.id[0] == '@') continue;
        var first = node.element;
        var owner = scope.id;
        var declaration: ?c.Id = if (node.declared) node.element else null;
        for (scopes, 0..) |other, j| {
            if (i == j) continue;
            const index = other.graph.index(node.id) orelse continue;
            const n = other.graph.nodes.items[index];
            if (node.declared and n.declared) continue;
            if (n.declared) {
                if (declaration != null) return ctx.unresolved(node.id);
                declaration = n.element;
                owner = other.id;
            } else if (declaration == null and j > i) owner = other.id;
            if (n.element.index() < first.index()) first = n.element;
        }
        if (first != node.element) {
            ids[node.element.index()] = first;
            changed = true;
        }
        entries[first.index()].scope = owner;
    };
    if (!changed) return;
    ctx.index.coalesce(ids);
    for (scopes) |*scope| {
        if (scope.element != .none) scope.element = ids[scope.element.index()];
        for (scope.graph.nodes.items) |*node| node.element = ids[node.element.index()];
        for (scope.graph.edges.items) |*edge| edge.element = ids[edge.element.index()];
    }
}

fn regionWidth(g: Grid) usize {
    for (0..g.h) |y| if (g.at(g.w - 1, y).role == .edgeLabel) return g.w + 3;
    return g.w + 2;
}
fn parallel(ctx: *Ctx, regions: []Grid, dir: Dir) !Grid {
    const hor = horizontal(dir);
    const extra: usize = @intFromBool(hor);
    var w: usize = 0;
    var h: usize = 0;
    var pos: usize = 0;
    for (regions) |g| {
        const rw = regionWidth(g);
        const rh = g.h + 2 + extra;
        if (hor) {
            w = @max(w, rw);
            h += rh + 1;
        } else {
            w = pos + rw % 2 + rw;
            pos += rw + 3;
            h = @max(h, rh);
        }
    }
    if (hor) h -= 1;
    if (h > ctx.rows) return ctx.heightExceeded();
    var art = try Grid.init(ctx, w, h);
    pos = 0;
    for (regions) |g| {
        const rw = regionWidth(g);
        const rh = g.h + 2 + extra;
        const x = if (hor) (if (reverse(dir)) w - rw else 0) else pos + rw % 2;
        const y = if (hor) pos else (h - rh + @as(usize, @intFromBool(reverse(dir)))) / 2;
        art.frame(x, y, rw, rh, .rect);
        art.blit(x + (rw - g.w) / 2, y + 1 + extra, g);
        pos += if (hor) rh + 1 else rw + 3;
    }
    return art;
}
const Box = struct {
    n: rt.Node,
    w: usize,
    h: usize,
    notes: []const Str = &.{},
    rtl: bool = false,
    fn draw(b: Box, ctx: *Ctx, g: *Grid, x: usize, y: usize, w: usize, h: usize) !void {
        g.owner = b.n.element;
        defer g.owner = .none;
        g.claim(x, y, w, h);
        if (b.n.inner) |inner| {
            g.markFrame(ctx, b.n.id, x, y, w, h);
            g.frame(x, y, w, h, .rect);
            const tx = if (b.rtl) w - width(b.n.name) - 3 else 1;
            g.write(x + tx, y, try c.fmt(ctx.a, " {s} ", .{b.n.name}), .text);
            for (b.notes, 0..) |note, i| g.write(x + 2, y + 1 + i, note, .edgeLabel);
            g.blit(x + (w - inner.w) / 2, y + b.notes.len + (h - inner.h - b.notes.len + 1) / 2, inner);
        } else {
            g.mark(ctx, b.n.id, x, y, w, h);
            g.frame(x, y, w, h, b.n.shape);
            if (b.notes.len > 0) {
                g.write(x + (w - width(b.n.name)) / 2, y + 1, b.n.name, .text);
                g.put(x, y + 2, "├", .border);
                g.line(x + 1, x + w - 1, y + 2, "─", .border);
                g.put(x + w - 1, y + 2, "┤", .border);
                for (b.notes, 0..) |line, idx| {
                    g.write(x + (w - width(line)) / 2, y + 3 + idx, line, .edgeLabel);
                }
            } else {
                g.write(x + (w - width(b.n.name)) / 2, y + h / 2, b.n.name, .text);
            }
        }
    }
};
fn canUseRouteDag(boxes: []const Box, edges: []const rt.Edge) bool {
    if (boxes.len < 3 or edges.len < 2) return false;
    for (boxes) |b| if (b.n.inner != null or b.notes.len > 0) return false;
    for (edges) |e| {
        if (e.from == e.to or width(e.label) > 20) return false;
    }
    return true;
}

fn layout(ctx: *Ctx, boxes: []Box, edges: []rt.Edge, dir: Dir) c.Err!Grid {
    const hor = horizontal(dir);
    const rev = reverse(dir);
    var maxw: usize = 0;
    var maxh: usize = 0;
    var sw: usize = 0;
    var sh: usize = 0;
    for (boxes) |box| {
        maxw = @max(maxw, box.w);
        maxh = @max(maxh, box.h);
        sw += box.w;
        sh += box.h;
    }
    if (edges.len == 0 and boxes.len > 1) {
        var placement = try @import("panels.zig").arrange(ctx, boxes, .{ .vertical = hor });
        for (boxes, placement.origins) |box, pt| {
            try box.draw(ctx, &placement.grid, pt.x, pt.y, box.w, box.h);
        }
        return placement.grid;
    }
    const order = try ctx.a.alloc(usize, boxes.len);
    if (!try @import("paths.zig").topoChain(ctx.a, edges, order)) {
        if (canUseRouteDag(boxes, edges)) {
            var graph = Graph{};
            for (boxes) |b| try graph.nodes.append(ctx.a, b.n);
            for (edges) |e| try graph.edges.append(ctx.a, e);
            if (rt.render(ctx, graph, dir, false)) |art| return art else |err| if (err != c.layout) return err;
        }
        return routed(ctx, boxes, edges, dir, maxw, maxh);
    }
    if (rev) std.mem.reverse(usize, order);
    const mid = if (hor) maxh / 2 else (maxw + 1) / 2;
    var w = if (hor) sw else mid * 2;
    const h = if (hor) maxh else sh + edges.len * 2;
    for (edges) |e| if (hor) {
        w += @max(4, width(e.label) + 3);
    } else {
        w = @max(w, mid + 1 + width(e.label));
    };
    var g = try Grid.init(ctx, w, h);
    var pos: usize = 0;
    const origins = try ctx.a.alloc(usize, boxes.len);
    for (order, 0..) |i, k| {
        const box = boxes[i];
        origins[i] = pos;
        try box.draw(ctx, &g, if (hor) pos else mid - box.w / 2, if (hor) mid - box.h / 2 else pos, box.w, box.h);
        pos += if (hor) box.w else box.h;
        if (k + 1 < order.len) for (edges) |e| {
            if ((if (rev) e.to else e.from) == i) {
                pos += if (hor) @max(4, width(e.label) + 3) else @as(usize, 2);
                break;
            }
        };
    }
    for (edges) |e| {
        g.owner = e.element;
        const n = boxes[e.from];
        const joint = rt.joint(n.n.shape, @backingInt(dir));
        const i = if (rev) e.to else e.from;
        if (hor) {
            const x = origins[i] + boxes[i].w;
            const end = x + @max(4, width(e.label) + 3);
            g.put(if (rev) end else x - 1, mid, joint, .border);
            g.line(x, end, mid, "─", .edge);
            g.put(if (rev) x else end - 1, mid, if (rev) "◄" else "▶", .edge);
            g.write(x + 1 + @as(usize, @intFromBool(rev)), mid - 1, e.label, .edgeLabel);
        } else {
            const y = origins[i] + boxes[i].h;
            const port = if (rev) y + 2 else y - 1;
            if (g.at(mid, port).role == .border) g.put(mid, port, joint, .border);
            const arrow = if (rev) y else y + 1;
            g.put(mid, if (rev) y + 1 else y, "│", .edge);
            g.put(mid, arrow, if (rev) "▲" else "▼", .edge);
            g.write(mid + 1, arrow, e.label, .edgeLabel);
        }
    }
    return g;
}
fn routed(ctx: *Ctx, boxes: []Box, edges: []rt.Edge, dir: Dir, maxw: usize, maxh: usize) !Grid {
    const hor = horizontal(dir);
    var used: usize = 0;
    var label: usize = 0;
    const ports = try ctx.a.alloc([2]usize, edges.len);
    const slots = try ctx.a.alloc(usize, boxes.len);
    @memset(slots, 1);
    const origins = try ctx.a.alloc(usize, boxes.len);
    for (edges, ports) |e, *p| {
        p[0] = slots[e.from];
        slots[e.from] += 1;
        p[1] = slots[e.to];
        slots[e.to] += 1;
        label = @max(label, width(e.label));
    }
    for (0..boxes.len) |i| {
        const k = if (reverse(dir)) boxes.len - 1 - i else i;
        origins[k] = used;
        if (hor) boxes[k].w = @max(boxes[k].w, slots[k] + 1) else boxes[k].h = @max(boxes[k].h, slots[k] + 1);
        used += 1 + if (hor) boxes[k].w else boxes[k].h;
    }
    used -= 1;
    const base = if (hor) maxh + 1 else maxw + 1;
    const total = if (hor) used else base + edges.len;
    const lx = total + if (hor) @as(usize, 2) else 1;
    var g = try Grid.init(ctx, if (label > 0) lx + label else total, if (hor) base + edges.len else used);
    for (boxes, origins[0..boxes.len]) |b, o| try b.draw(ctx, &g, if (hor) o else 0, if (hor) maxh - b.h else o, if (hor) b.w else maxw, b.h);
    for (edges, ports, 0..) |e, *p, i| {
        g.owner = e.element;
        const rail = base + i;
        p[0] += origins[e.from];
        p[1] += origins[e.to];
        for (p.*, 0..) |v, k| {
            if (e.from == e.to and k == 0) {
                if (hor) g.at(v, maxh - 1).path_origin = true else g.at(maxw - 1, v).path_origin = true;
            }
            if (hor) {
                g.put(v, maxh - 1, "┬", .border);
                g.put(v, maxh, if (k == 0) "│" else "▲", .edge);
                for (base..rail) |r| g.put(v, r, "│", .edge);
                g.put(v, rail, if (v < p[1 - k]) "└" else "┘", .edge);
            } else {
                const existing = g.at(maxw - 1, v).stroke;
                g.put(maxw - 1, v, if (existing == .west) "┼" else "├", .border);
                g.put(maxw, v, if (k == 0) "─" else "◄", .edge);
                g.line(base, rail, v, "─", .edge);
                g.put(rail, v, if (v < p[1 - k]) "┐" else "┘", .edge);
            }
        }
        g.write(lx, if (hor) rail else p[0], e.label, .edgeLabel);
    }
    for (ports, edges, 0..) |pair, e, i| {
        g.owner = e.element;
        @import("paths.zig").rail(&g, hor, base + i, pair, if (hor) "─" else "│");
    }
    return g;
}
pub fn arrange(ctx: *Ctx, scopes: []const Scope) c.Err!Grid {
    for (scopes, 0..) |scope, i| for (scopes[0..i]) |prev| for (scope.graph.nodes.items) |n| {
        if (n.id[0] == '@') continue;
        if (prev.graph.index(n.id)) |idx| {
            if (n.declared and prev.graph.nodes.items[idx].declared) continue;
            return @import("cross.zig").render(ctx, scopes, true);
        }
    };
    const arts = try ctx.a.alloc(Grid, scopes.len);
    var i = scopes.len;
    while (i > 0) {
        i -= 1;
        const scope = scopes[i];
        if (scope.graph.nodes.items.len == 0) continue;
        const boxes = try ctx.a.alloc(Box, scope.graph.nodes.items.len);
        for (scope.graph.nodes.items, boxes) |node, *b| {
            const notes: []const Str = if (node.note.len > 0) try c.wrapLines(ctx.a, node.note, 28) else &.{};
            const note_dim = c.measureLines(notes);
            b.* = .{
                .n = node,
                .w = @max(width(node.name), note_dim[0]) + 4,
                .h = 3 + if (notes.len > 0) 1 + notes.len else @as(usize, 0),
                .notes = notes,
            };
            var regions: c.List(Grid) = .empty;
            var dir = scope.dir;
            var section_count: usize = 0;
            for (scopes[i + 1 ..], i + 1..) |sub, k| if (sub.parent == i and eq(sub.id, node.id)) {
                section_count += 1;
                if (section_count > 8) return error.StateRegions;
                if (sub.graph.nodes.items.len == 0) continue;
                try regions.append(ctx.a, arts[k]);
                dir = sub.dir;
            };
            if (section_count != 0) {
                if (regions.items.len == 0) return c.layout;
                const multi = section_count > 1;
                var available = ctx.*;
                available.rows -|= notes.len + 2;
                available.cols -|= 2;
                const inner = if (multi) parallel(&available, regions.items, dir) catch |err| blk: {
                    if (err != error.TooWide and err != c.limit) return err;
                    // Only change the packing of finished regions, not their internal direction.
                    try ctx.work.candidate();
                    break :blk try parallel(&available, regions.items, if (horizontal(dir)) .td else .lr);
                } else regions.items[0];
                b.n.inner = inner;
                b.rtl = dir == .rl;
                b.w = @max(b.w, regionWidth(inner));
                b.h = inner.h + notes.len + 2 + @as(usize, @intFromBool(!multi and horizontal(scope.dir)));
            }
        }
        if (i != 0) try ctx.work.candidate();
        arts[i] = try layout(ctx, boxes, scope.graph.edges.items, scope.dir);
    }
    return arts[0];
}
