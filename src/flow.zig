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
const Node = rt.Node;
const Graph = rt.Graph;
const Dir = rt.Dir;

fn ident(b: u8) bool {
    return b >= 128 or std.ascii.isAlphanumeric(b) or b == '_';
}
fn endId(s: Str) usize {
    for (s, 0..) |b, i| if (!ident(b) and !(b == '-' and i != 0 and i + 1 < s.len and ident(s[i + 1]))) return i;
    return s.len;
}
fn until(s: *Str, end: Str) !Str {
    var q = false;
    for (s.*, 0..) |b, i| {
        if (b == '"' and !c.escaped(s.*, i)) q = !q;
        if (!q and starts(s.*[i..], end)) {
            const before = s.*[0..i];
            s.* = trim(s.*[i + end.len ..]);
            return before;
        }
    }
    return bad;
}
fn shape(s: Str) c.Shape {
    if (c.oneOf(s, "rounded stadium pill terminal cyl cylinder database db circle circ sm-circ small-circle dbl-circ double-circle fr-circ framed-circle start stop event delay cloud bang")) return .round;
    if (c.oneOf(s, "diam diamond decision question hex hexagon prepare")) return .diamond;
    return .rect;
}
fn attributes(ctx: *c.Parser, n: *Node, s: *Str) !void {
    const body = s.*[2..];
    var quoted = false;
    var depth: usize = 0;
    var start: usize = 0;
    for (body, 0..) |ch, i| {
        if (ch == '"' and !c.escaped(body, i)) quoted = !quoted;
        if (quoted) continue;
        if (ch == '{' or ch == '[') depth += 1;
        if (depth != 0) {
            if (ch == '}' or ch == ']') depth -= 1;
            continue;
        }
        if (ch != ',' and ch != '}') continue;
        const key, const value = c.cut(body[start..i], ":") orelse return bad;
        if (key.len == 0 or value.len == 0) return bad;
        if (eq(key, "shape")) n.shape = shape(c.unquote(value));
        if (eq(key, "label")) {
            const name = try c.label(ctx.a, value);
            if (width(name) == 0) return bad;
            n.name = name;
        }
        if (ch == '}') {
            n.explicit = true;
            s.* = trim(body[i + 1 ..]);
            return;
        }
        start = i + 1;
    }
    return bad;
}
fn identity(ctx: *c.Parser, key: Str, token: Str, kind: c.source_map.Kind) !c.Id {
    if (key.len > 0) for (ctx.index.entries.items) |*entry| {
        if (!eq(entry.key, key) or (entry.kind != .node and entry.kind != .group)) continue;
        if (kind == .group) {
            if (entry.kind == .group) return bad;
            entry.kind = kind;
        }
        try ctx.index.reference(entry.id, token);
        return entry.id;
    };
    return ctx.index.add(kind, key, token);
}

fn parseNode(ctx: *c.Parser, g: *Graph, s: *Str) !usize {
    const start = s.*;
    const len = endId(s.*);
    if (len == 0) return bad;
    const id = s.*[0..len];
    if (width(id) == 0) return bad;
    s.* = trim(s.*[len..]);
    var n = Node{ .id = id, .name = id };
    if (starts(s.*, "@{")) {
        try attributes(ctx, &n, s);
    } else {
        const open = [_]Str{ "(((", "[[", "[(", "((", "([", "{{", "[", "(", "{", ">" };
        const close = [_]Str{ ")))", "]]", ")]", "))", "])", "}}", "]", ")", "}", "]" };
        for (open, close, 0..) |l, r, i| if (starts(s.*, l)) {
            s.* = s.*[l.len..];
            n.name = try c.label(ctx.a, try until(s, r));
            if (width(n.name) == 0) return bad;
            n.explicit = true;
            n.shape = switch (i) {
                0, 2, 3, 4, 7 => .round,
                5, 8 => .diamond,
                else => .rect,
            };
            break;
        };
    }
    if (starts(s.*, ":::")) {
        const k = endId(s.*[3..]) + 3;
        try ctx.classes(id, s.*[3..k]);
        s.* = trim(s.*[k..]);
    }
    n.element = try identity(ctx, id, trim(start[0 .. start.len - s.len]), .node);
    return g.add(ctx.a, n, ctx.limits.max_nodes);
}
fn endpoints(ctx: *c.Parser, g: *Graph, s: *Str) ![]usize {
    var nodes: c.List(usize) = .empty;
    while (true) {
        if (nodes.items.len >= ctx.limits.max_nodes) return error.LimitNodes;
        try nodes.append(ctx.a, try parseNode(ctx, g, s));
        if (!starts(s.*, "&")) return nodes.items;
        s.* = trim(s.*[1..]);
    }
}
fn operator(s: *Str) !rt.Edge {
    var e = rt.Edge{ .from = 0, .to = 0, .head = .none };
    if (s.len == 0) return bad;
    if (s.*[0] == '~') {
        const k = std.mem.findNone(u8, s.*, "~") orelse s.len;
        if (k < 3) return bad;
        e.line = .invisible;
        s.* = trim(s.*[k..]);
        return e;
    }
    e.tail = switch (s.*[0]) {
        '<' => .arrow,
        'o' => .circle,
        'x' => .cross,
        else => .none,
    };
    if (e.tail != .none) s.* = s.*[1..];
    const k = std.mem.findNone(u8, s.*, "-.=") orelse s.len;
    if (k < 2) return bad;
    const body = s.*[0..k];
    if (std.mem.allEqual(u8, body, '=')) {
        e.line = .thick;
    } else if (std.mem.allEqual(u8, body, '-')) {
        e.line = .solid;
    } else if (eq(body, "-.") or eq(body, ".-") or (body[0] == '-' and body[k - 1] == '-' and std.mem.allEqual(u8, body[1 .. k - 1], '.'))) {
        e.line = .dotted;
    } else return bad;
    s.* = s.*[k..];
    if (s.len != 0) {
        if (s.*[0] == '>') e.head = .arrow else if (s.len == 1 or s.*[1] == '|' or std.ascii.isWhitespace(s.*[1])) {
            e.head = switch (s.*[0]) {
                'o' => .circle,
                'x' => .cross,
                else => .none,
            };
        }
        if (e.head != .none) s.* = s.*[1..];
    }
    s.* = trim(s.*);
    return e;
}
fn inlineTextPrefix(s: Str) bool {
    const rest = if (s.len > 0 and (s[0] == '<' or s[0] == 'o' or s[0] == 'x')) s[1..] else s;
    return starts(rest, "-- ") or starts(rest, "== ") or starts(rest, "-. ");
}
fn statement(ctx: *c.Parser, g: *Graph, input: Str) !void {
    var s = input;
    var from = try endpoints(ctx, g, &s);
    if (s.len == 0) for (from) |idx| {
        g.nodes.items[idx].declared = true;
    };
    while (s.len != 0) {
        const at = endId(s);
        const external = if (at > 0 and at < s.len and s[at] == '@') s[0..at] else "";
        if (external.len != 0) s = s[at + 1 ..];
        const old = s;
        var e = try operator(&s);
        e.external = external;
        if (e.line != .invisible and starts(s, "|")) {
            s = s[1..];
            e.label = try c.label(ctx.a, try until(&s, "|"));
            if (width(e.label) == 0) return bad;
        } else if (e.line != .invisible and e.head == .none and inlineTextPrefix(old)) {
            var quote = false;
            for (s, 0..) |b, i| {
                if (b == '"' and !c.escaped(s, i)) quote = !quote;
                if (i == 0 or quote or (b != '-' and b != '=' and b != '.')) continue;
                var tail = s[i..];
                const op = operator(&tail) catch continue;
                if (op.line != e.line) continue;
                e.head = op.head;
                e.label = try c.label(ctx.a, s[0..i]);
                if (e.label.len != 0 and width(e.label) == 0) return bad;
                s = tail;
                break;
            }
        }
        if (s.len == 0) {
            ctx.missingEndpoint(input);
            return bad;
        }
        const token = trim(old[0 .. old.len - s.len]);
        const to = try endpoints(ctx, g, &s);
        if (external.len != 0 and (from.len != 1 or to.len != 1)) return bad;
        const reversed = e.tail == .arrow and e.head != .arrow;
        e.reversed = reversed;
        if (reversed) std.mem.swap(rt.Head, &e.head, &e.tail);
        if (to.len > (ctx.limits.max_edges - ctx.edge_count) / from.len) return error.LimitEdges;
        const count = from.len * to.len;
        if (count > 1) {
            try g.edges.ensureUnusedCapacity(ctx.a, count);
            try ctx.index.entries.ensureUnusedCapacity(ctx.a, count);
            try ctx.index.references.ensureUnusedCapacity(ctx.a, count);
        }
        for (from) |u| for (to) |v| {
            e.from = if (reversed) v else u;
            e.to = if (reversed) u else v;
            if (ctx.edge_count & 255 == 255) try ctx.check();
            e.element = try ctx.index.edge(.relationship, token, .{
                .ends = .{ g.nodes.items[u].element, g.nodes.items[v].element },
                .marks = if (reversed) .{ @tagName(e.head), @tagName(e.tail) } else .{ @tagName(e.tail), @tagName(e.head) },
            });
            if (external.len > 0) {
                ctx.index.entries.items[e.element.index()].key = external;
                try ctx.index.reference(e.element, external);
            }
            e.id = ctx.edge_count;
            ctx.edge_count += 1;
            try g.link(ctx.a, e, ctx.limits.max_edges);
        };
        from = to;
    }
}
fn simple(ctx: *Ctx, g: Graph) !?Grid {
    const nodes = g.nodes.items;
    const edges = g.edges.items;
    if (edges.len == 0 or edges.len > 8 or nodes.len != edges.len + 1) return null;
    var longest: usize = 0;
    var widest: usize = 0;
    for (nodes) |n| if (!n.explicit or n.shape != .rect or n.inner != null or c.find(n.name, "\\n") != null or width(n.name) > 28) return null;
    for (edges, 0..) |e, i| {
        if (e.tail != .none or e.head != .arrow or e.line != .solid or (edges.len > 1 and e.style != null)) return null;
        if (e.from != 0 or e.to != i + 1) return null;
        widest = @max(widest, width(nodes[e.to].name) + 4);
        longest = @max(longest, width(e.label));
    }
    const left = width(nodes[0].name) + 4;
    if (edges.len == 1) {
        if (longest == 0) return null;
        const w = @min(ctx.cols, left + widest + longest + 3);
        if (w < left + widest + longest + 2) return error.TooWide;
        var art = try Grid.init(ctx, w, 3);
        art.owner = nodes[0].element;
        art.node(0, 0, left, nodes[0].name);
        art.owner = nodes[1].element;
        art.node(w - widest, 0, widest, nodes[1].name);
        art.mark(ctx, nodes[0].id, 0, 0, left, 3);
        art.mark(ctx, nodes[1].id, w - widest, 0, widest, 3);
        art.owner = edges[0].element;
        art.put(left - 1, 1, "├", .border);
        const style = edges[0].style;
        art.caption(left + 1, 0, edges[0].label, style);
        for (left..w - widest - 1) |col| art.stroke(col, 1, "─", style);
        art.stroke(w - widest - 1, 1, "▶", style);
        return art;
    }
    const x = left + @max(5, longest + 3);
    const last = (edges.len - 1) * 4 + 1;
    const mid = (last + 1) / 2;
    var art = try Grid.init(ctx, x + widest, last + 2);
    art.owner = nodes[0].element;
    art.node(0, mid - 1, left, nodes[0].name);
    art.mark(ctx, nodes[0].id, 0, mid - 1, left, 3);
    for (1..last + 1) |y| {
        var claims = c.Owners{};
        for (edges, 0..) |e, i| {
            const branch = i * 4 + 1;
            if (y >= @min(branch, mid) and y <= @max(branch, mid)) try claims.add(ctx.work.a, e.element);
        }
        if (y == mid) art.shared(left - 1, mid, "├", .border, claims);
        const glyph: Str = if (y == 1) "┌" else if (y == last) "└" else if ((y - 1) % 4 == 0) (if (y == mid) "┼" else "├") else if (y == mid) "┤" else "│";
        art.shared(left, y, glyph, .edge, claims);
    }
    for (edges, 0..) |e, i| {
        const y = i * 4 + 1;
        const name = nodes[e.to].name;
        art.owner = nodes[e.to].element;
        art.node(x, y - 1, width(name) + 4, name);
        art.mark(ctx, nodes[e.to].id, x, y - 1, width(name) + 4, 3);
        art.owner = e.element;

        art.line(left + 1, x - 1, y, "─", .edge);
        art.put(x - 1, y, "▶", .edge);
        art.write(left + 1, y - 1, e.label, .edgeLabel);
    }
    return art;
}
const Scope = rt.Scope;

fn hasLabelSegment(list: Str, item: Str) bool {
    var it = std.mem.splitSequence(u8, list, " / ");
    while (it.next()) |seg| if (eq(seg, item)) return true;
    return false;
}

fn namedEdge(scopes: []Scope, key: Str) !?*rt.Edge {
    var found: ?*rt.Edge = null;
    for (scopes) |scope| {
        if (scope.graph.index(key) != null or eq(scope.id, key)) return bad;
        for (scope.graph.edges.items) |*e| if (eq(e.external, key)) {
            if (found != null) return bad;
            found = e;
        };
    }
    return found;
}

const Annotation = struct { id: Str, key: Str, value: Str };

fn parseAnnotations(a: c.Alloc, s: Str, out: *c.List(Annotation)) !bool {
    const at = endId(s);
    if (at == 0 or !starts(s[at..], "@{") or !c.ends(s, "}")) return false;
    const body = s[at + 2 .. s.len - 1];
    const start_len = out.items.len;
    var quoted = false;
    var depth: usize = 0;
    var start: usize = 0;
    for (body, 0..) |ch, i| {
        if (ch == '"' and !c.escaped(body, i)) quoted = !quoted;
        if (quoted) continue;
        if (ch == '{' or ch == '[') depth += 1;
        if (depth != 0) {
            if (ch == '}' or ch == ']') depth -= 1;
            continue;
        }
        if (ch != ',' and i + 1 < body.len) continue;
        if (ch == ',' and i + 1 == body.len) {
            out.shrinkRetainingCapacity(start_len);
            return false;
        }
        const part = body[start..if (ch == ',') i else body.len];
        const key, const value = c.cut(part, ":") orelse {
            out.shrinkRetainingCapacity(start_len);
            return false;
        };
        if (!c.oneOf(key, "step view animate animation curve")) {
            out.shrinkRetainingCapacity(start_len);
            return false;
        }
        try out.append(a, .{ .id = s[0..at], .key = key, .value = c.unquote(value) });
        start = i + 1;
    }
    if (quoted or depth != 0 or out.items.len == start_len) {
        out.shrinkRetainingCapacity(start_len);
        return false;
    }
    return true;
}

fn ownerScope(scopes: []const Scope, id: Str) usize {
    for (scopes[1..], 1..) |s, idx| {
        if (s.id.len > 0 and eq(s.id, id)) return idx;
    }
    var first: ?usize = null;
    var order: usize = std.math.maxInt(usize);
    for (scopes, 0..) |s, idx| {
        const ni = s.graph.index(id) orelse continue;
        const n = s.graph.nodes.items[ni];
        if (n.explicit or n.declared) return idx;
        if (n.order < order) {
            order = n.order;
            first = idx;
        }
    }
    return first orelse 0;
}

fn hideStyle(ctx: *c.Parser, id: Str) void {
    if (id.len == 0) return;
    for (ctx.styles.items) |*st| if (eq(st.id, id)) {
        st.hidden = true;
    };
}

fn collapseScopes(ctx: *c.Parser, scopes: []Scope, collapsed_flags: []const bool, collapsed_tokens: []const Str) ![]Scope {
    var any_collapsed = false;
    for (collapsed_flags[1..]) |flag| if (flag) {
        any_collapsed = true;
        break;
    };
    if (!any_collapsed) return scopes;

    const a = ctx.a;
    const collapsed_root = try a.alloc(?usize, scopes.len);
    @memset(collapsed_root, null);
    for (1..scopes.len) |s| {
        var cur = s;
        var top: ?usize = null;
        while (cur != 0) {
            if (collapsed_flags[cur]) top = cur;
            cur = scopes[cur].parent;
        }
        collapsed_root[s] = top;
    }

    const hidden_nodes = try a.alloc(usize, scopes.len);
    @memset(hidden_nodes, 0);
    const aggregated_links = try a.alloc(usize, scopes.len);
    @memset(aggregated_links, 0);
    var seen_hidden: c.List(Str) = .empty;
    for (scopes, 0..) |scope, si| {
        if (si > 0) if (collapsed_root[si]) |root_s| if (root_s != si) {
            hideStyle(ctx, scope.id);
            ctx.index.entries.items[scope.element.index()].representative = scopes[root_s].element;
        };
        for (scope.graph.nodes.items) |n| {
            const owner = ownerScope(scopes, n.id);
            const root_s = collapsed_root[owner] orelse continue;
            // A scope ID itself is represented by the summary node if it is the root.
            if (eq(n.id, scopes[root_s].id)) continue;
            const dup = for (seen_hidden.items) |old| {
                if (eq(old, n.id)) break true;
            } else false;
            if (!dup) {
                try seen_hidden.append(a, n.id);
                hidden_nodes[root_s] += 1;
                hideStyle(ctx, n.id);
                ctx.index.entries.items[n.element.index()].representative = scopes[root_s].element;
            }
        }
    }
    for (1..scopes.len) |s| {
        if (collapsed_root[s] == s and hidden_nodes[s] == 0) return bad;
    }

    var kept: c.List(Scope) = .empty;
    const scope_map = try a.alloc(usize, scopes.len);
    @memset(scope_map, 0);
    for (scopes, 0..) |scope, s| {
        if (collapsed_root[s] != null) continue;
        scope_map[s] = kept.items.len;
        try kept.append(a, .{
            .element = scope.element,
            .parent = if (s == 0) 0 else scope_map[scope.parent],
            .dir = scope.dir,
            .id = scope.id,
            .title = scope.title,
            .order = scope.order,
        });
    }

    // Insert one explicit summary node for each top-level collapsed subgraph.
    for (1..scopes.len) |r| {
        if (collapsed_root[r] != r) continue;
        const parent_idx = scope_map[scopes[r].parent];
        const summary = try c.fmt(a, "{s}\\n[{d} {s}]", .{
            scopes[r].title,
            hidden_nodes[r],
            if (hidden_nodes[r] == 1) @as(Str, "node") else "nodes",
        });
        kept.items[parent_idx].graph.order = scopes[r].order;
        _ = try kept.items[parent_idx].graph.add(a, .{
            .element = scopes[r].element,
            .id = scopes[r].id,
            .name = summary,
            .shape = .rect,
            .explicit = true,
            .declared = true,
        }, ctx.limits.max_nodes);
    }

    // Preserve all non-hidden nodes in their owning (and referencing) kept scopes.
    for (scopes, 0..) |scope, s| {
        if (collapsed_root[s] != null) continue;
        const dst = &kept.items[scope_map[s]].graph;
        for (scope.graph.nodes.items) |n| {
            const owner = ownerScope(scopes, n.id);
            if (collapsed_root[owner] != null) continue;
            dst.order = n.order;
            _ = try dst.add(a, n, ctx.limits.max_nodes);
        }
    }

    // Remap and aggregate edges across collapsed boundaries.
    for (scopes, 0..) |scope, s| {
        for (scope.graph.edges.items) |edge| {
            const raw_u = scope.graph.nodes.items[edge.from].id;
            const raw_v = scope.graph.nodes.items[edge.to].id;
            const ru = collapsed_root[ownerScope(scopes, raw_u)];
            const rv = collapsed_root[ownerScope(scopes, raw_v)];
            if (ru != null and ru == rv) {
                ctx.index.entries.items[edge.element.index()].representative = scopes[ru.?].element;
                if (edge.style) |st_idx| ctx.styles.items[st_idx].hidden = true;
                continue;
            }
            const u_id = if (ru) |r| scopes[r].id else raw_u;
            const v_id = if (rv) |r| scopes[r].id else raw_v;
            const dst_scope_idx: usize = if (collapsed_root[s] == null)
                scope_map[s]
            else if (ru) |r|
                scope_map[scopes[r].parent]
            else
                0;
            const dst_g = &kept.items[dst_scope_idx].graph;
            dst_g.order = edge.order;
            const u_idx = try dst_g.add(a, .{ .element = if (ru) |r| scopes[r].element else scope.graph.nodes.items[edge.from].element, .id = u_id, .name = u_id }, ctx.limits.max_nodes);
            const v_idx = try dst_g.add(a, .{ .element = if (rv) |r| scopes[r].element else scope.graph.nodes.items[edge.to].element, .id = v_id, .name = v_id }, ctx.limits.max_nodes);
            if (ru != null or rv != null) {
                var merged = false;
                for (dst_g.edges.items) |*prev| {
                    if (prev.from != u_idx or prev.to != v_idx or prev.line != edge.line or prev.head != edge.head or prev.tail != edge.tail or prev.style != edge.style) continue;
                    if (edge.label.len != 0) {
                        if (prev.label.len == 0) {
                            prev.label = edge.label;
                        } else if (!hasLabelSegment(prev.label, edge.label)) {
                            prev.label = try c.fmt(a, "{s} / {s}", .{ prev.label, edge.label });
                        }
                    }
                    if (ru) |r| aggregated_links[r] += 1;
                    if (rv) |r| if (ru == null or ru.? != r) {
                        aggregated_links[r] += 1;
                    };
                    ctx.index.entries.items[edge.element.index()].representative = prev.element;
                    merged = true;
                    break;
                }
                if (merged) continue;
            }
            var remapped = edge;
            remapped.from = u_idx;
            remapped.to = v_idx;
            try dst_g.link(a, remapped, ctx.limits.max_edges);
        }
    }

    for (1..scopes.len) |r| {
        if (collapsed_root[r] != r) continue;
        const msg = if (aggregated_links[r] > 0)
            try c.fmt(a, "subgraph {s} collapsed ({d} {s} hidden, {d} {s} aggregated)", .{
                scopes[r].id,
                hidden_nodes[r],
                if (hidden_nodes[r] == 1) @as(Str, "node") else "nodes",
                aggregated_links[r],
                if (aggregated_links[r] == 1) @as(Str, "link") else "links",
            })
        else
            try c.fmt(a, "subgraph {s} collapsed ({d} {s} hidden)", .{
                scopes[r].id,
                hidden_nodes[r],
                if (hidden_nodes[r] == 1) @as(Str, "node") else "nodes",
            });
        try ctx.warnAt(collapsed_tokens[r], .collapsed, msg);
    }
    return kept.items;
}

fn bindEdges(ctx: *c.Parser, scopes: []Scope, annotations: []const Annotation, collapsed_flags: []bool, collapsed_tokens: []Str) !void {
    if (ctx.link_rules.items.len != 0 and ctx.edge_count == 0) return ctx.unresolved(ctx.link_rules.items[0].indices);
    const styles = if (ctx.link_rules.items.len != 0) try ctx.linkStyles() else null;
    for (scopes) |scope| for (scope.graph.edges.items) |*e| {
        if (e.external.len > 0) _ = try namedEdge(scopes, e.external);
        e.style = try ctx.bindEdge(e.external, if (styles) |indices| indices[e.id] else .empty);
        if (e.style != null and e.line == .invisible) {
            ctx.styles.items[e.style.?].hidden = true;
            const token = ctx.index.firstToken(e.element);
            try ctx.warnAt(token, .invisible_style, try c.fmt(ctx.a, "edge {d}: invisible link has no visible spans to style", .{e.id}));
        }
    };
    for (annotations) |attr| {
        if (attr.value.len == 0) return bad;
        if (c.ieq(attr.key, "view")) {
            if (!c.oneOf(attr.value, "expanded collapsed")) return bad;
            const scope_idx = for (scopes[1..], 1..) |scope, idx| {
                if (eq(scope.id, attr.id)) break idx;
            } else return ctx.unresolved(attr.id);
            try ctx.index.reference(scopes[scope_idx].element, attr.id);
            collapsed_flags[scope_idx] = c.ieq(attr.value, "collapsed");
            collapsed_tokens[scope_idx] = attr.id;
            continue;
        }
        const e = try namedEdge(scopes, attr.id) orelse return ctx.unresolved(attr.id);
        try ctx.index.reference(e.element, attr.id);
        if (c.ieq(attr.key, "step")) {
            const step = std.fmt.parseInt(usize, attr.value, 10) catch return bad;
            e.label = trim(try c.fmt(ctx.a, "[{d}] {s}", .{ step, e.label }));
            try ctx.warnAt(attr.id, .static_animation, "animation steps shown as static edge labels");
        } else try ctx.warnAt(attr.id, .unsupported_animation, "edge animation or curve cannot be displayed in a character diagram");
    }
}
fn plain(ctx: *Ctx, graph: Graph, dir: Dir) c.Err!Grid {
    if (dir == .lr) if (try simple(ctx, graph)) |art| return art;
    return rt.render(ctx, graph, dir, false);
}

pub fn parse(ctx: *c.Parser, lines: []const Str, dir: Dir) c.Err![]const Scope {
    var scopes: c.List(Scope) = .empty;
    var annotations: c.List(Annotation) = .empty;
    try scopes.append(ctx.a, .{ .dir = dir });
    var cur: usize = 0;
    var depth: usize = 0;
    for (lines, 0..) |s, order| {
        try ctx.locate(s);
        scopes.items[cur].graph.order = order;
        if (try ctx.directive(s, .flow)) continue;
        if (try parseAnnotations(ctx.a, s, &annotations)) continue;
        if (starts(s, "subgraph ")) {
            const title = trim(s[9..]);
            const n = endId(title);
            const key = title[0..n];
            const rest = trim(title[n..]);
            const name = if (starts(rest, "[") and c.ends(rest, "]")) rest[1 .. rest.len - 1] else title;
            if (name.len == 0) return bad;
            if (depth == 12) return error.FlowDepth;
            if (scopes.items.len - 1 >= ctx.limits.max_scopes) return error.LimitScopes;
            depth += 1;
            const scope = Scope{
                .element = try identity(ctx, if (rest.len == 0 or starts(rest, "[")) key else "", s, .group),
                .order = order,
                .parent = cur,
                .id = if (rest.len == 0 or starts(rest, "[")) key else "",
                .title = try c.label(ctx.a, name),
                .dir = scopes.items[cur].dir,
            };
            cur = scopes.items.len;
            try scopes.append(ctx.a, scope);
        } else if (eq(s, "end")) {
            if (cur == 0) return bad;
            cur = scopes.items[cur].parent;
            depth -= 1;
        } else if (starts(s, "direction ")) {
            scopes.items[cur].dir = try Dir.parse(trim(s[10..]));
        } else try statement(ctx, &scopes.items[cur].graph, s);
    }
    if (cur != 0) return bad;
    for (scopes.items, 0..) |scope, i| {
        if (scope.graph.nodes.items.len != 0) continue;
        for (scopes.items[i + 1 ..]) |child| {
            if (child.parent == i) break;
        } else {
            ctx.location = if (i == 0) null else ctx.index.range(ctx.index.firstToken(scope.element));
            return bad;
        }
    }
    if (scopes.items.len > 1) {
        const entries = ctx.index.entries.items;
        const orders = try ctx.a.alloc(usize, entries.len);
        @memset(orders, std.math.maxInt(usize));
        for (scopes.items, 0..) |scope, i| {
            if (i != 0) entries[scope.element.index()].scope = scopes.items[scope.parent].id;
            for (scope.graph.edges.items) |edge| entries[edge.element.index()].scope = scope.id;
            for (scope.graph.nodes.items) |node| {
                const idx = node.element.index();
                if (entries[idx].kind == .group) {
                    if (node.explicit) return ctx.unresolved(node.id);
                    continue;
                }
                const order = if (node.explicit or node.declared) 0 else node.order + 1;
                if (order >= orders[idx]) continue;
                orders[idx] = order;
                entries[idx].scope = scope.id;
            }
        }
    }
    const collapsed_flags = try ctx.a.alloc(bool, scopes.items.len);
    @memset(collapsed_flags, false);
    const collapsed_tokens = try ctx.a.alloc(Str, scopes.items.len);
    @memset(collapsed_tokens, "");
    try bindEdges(ctx, scopes.items, annotations.items, collapsed_flags, collapsed_tokens);
    return collapseScopes(ctx, scopes.items, collapsed_flags, collapsed_tokens);
}

fn flat(ctx: *Ctx, g: Graph, axis: Dir) c.Err!Grid {
    return plain(ctx, g, axis) catch |err| {
        if (err != error.TooWide or ctx.cols < 5) return err;
        var folded = false;
        var copy = g;
        copy.nodes = .fromOwnedSlice(try ctx.a.dupe(Node, g.nodes.items));
        for (copy.nodes.items) |*node| {
            const col = c.wordWidth(node.name) orelse continue;
            node.name = try std.mem.join(ctx.a, "\\n", try c.wrapLines(ctx.a, node.name, col));
            folded = true;
        }
        if (!folded) return err;
        try ctx.work.candidate();
        return plain(ctx, copy, axis);
    };
}

// Keep a leaf's independent drawing if it introduces neither extra
// crossings nor extra legend entries compared with the frame router.
const Defects = struct {
    crossings: usize = 0,
    legends: usize = 0,

    fn count(art: Grid) Defects {
        var result = Defects{};
        var last: ?usize = null;
        for (art.cells, 0..) |cell, i| {
            if (cell.stroke.isCrossing()) result.crossings += 1;
            if (cell.stroke == .legend and last != i / art.w) {
                result.legends += 1;
                last = i / art.w;
            }
        }
        return result;
    }
};

fn leaf(ctx: *Ctx, graph: Graph, dir: Dir) c.Err!Grid {
    const art = flat(ctx, graph, dir) catch |err| switch (err) {
        error.LayoutUnsupported, error.TooWide => {
            try ctx.work.candidate();
            return rt.render(ctx, graph, dir, true);
        },
        else => return err,
    };
    const original = Defects.count(art);
    if (art.h <= ctx.rows and original.crossings == 0 and original.legends == 0) return art;
    try ctx.work.candidate();
    const alternative = rt.render(ctx, graph, dir, true) catch |err| switch (err) {
        error.LayoutUnsupported, error.TooWide => return art,
        else => return err,
    };
    if (alternative.h > ctx.rows) return art;
    if (art.h > ctx.rows) return alternative;
    const other = Defects.count(alternative);
    if (original.crossings > other.crossings or original.legends > other.legends) return alternative;
    return art;
}

pub fn layout(ctx: *Ctx, active_scopes: []const Scope) c.Err!Grid {
    if (active_scopes.len == 1) return flat(ctx, active_scopes[0].graph, active_scopes[0].dir);
    for (active_scopes, 0..) |scope, i| {
        for (active_scopes[0..i]) |prev| for (scope.graph.nodes.items) |n| {
            if (prev.graph.index(n.id) != null) return @import("cross.zig").render(ctx, active_scopes, false);
        };
    }
    var count: usize = 0;
    var link_count: usize = 0;
    var i = active_scopes.len;
    const frames = try ctx.a.alloc(Grid, i);
    // Synthetic frame nodes exist only in this traversal.
    const working = try ctx.a.dupe(Scope, active_scopes);
    for (working) |*scope| scope.graph.nodes = .fromOwnedSlice(try ctx.a.dupe(Node, scope.graph.nodes.items));
    while (i != 0) {
        i -= 1;
        const scope = &working[i];
        var has_frames = false;
        for (active_scopes[i + 1 ..], i + 1..) |child, k| if (child.parent == i) {
            has_frames = true;
            const id = if (child.id.len > 0) child.id else try c.fmt(ctx.a, "@{d}", .{k});
            if (scope.graph.index(id)) |v| if (scope.graph.nodes.items[v].explicit) return c.layout;
            _ = try scope.graph.add(ctx.a, .{ .element = child.element, .id = id, .name = child.title, .inner = frames[k], .explicit = true }, ctx.limits.max_nodes);
        };
        count += scope.graph.nodes.items.len;
        link_count += scope.graph.edges.items.len;
        if (count > ctx.limits.max_nodes) return error.LimitNodes;
        if (link_count > ctx.limits.max_edges) return error.LimitEdges;
        if (i != 0) try ctx.work.candidate();
        if (has_frames or scope.graph.edges.items.len == 0) {
            // Keep the frame router's alignment and padding for containers
            // and isolated boxes, including on an exact-width retry.
            frames[i] = try rt.render(ctx, scope.graph, scope.dir, true);
            continue;
        }
        // An independent leaf can lay out its edges like a standalone
        // graph within the space left by the enclosing borders.
        var inner = ctx.*;
        var ancestor = i;
        while (ancestor != 0) : (ancestor = working[ancestor].parent) {
            inner.cols -|= 2;
            inner.rows -|= 2;
        }
        frames[i] = try leaf(&inner, scope.graph, scope.dir);
    }
    return frames[0];
}
