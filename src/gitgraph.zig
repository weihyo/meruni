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
const Branch = struct {
    element: c.Id,
    name: Str,
    fork: ?usize = null,
    head: ?usize = null,
    used: bool = false,
    order: ?i32 = null,

    fn less(branches: []const Branch, i: usize, j: usize) bool {
        const x = branches[i].order orelse std.math.maxInt(i32);
        const y = branches[j].order orelse std.math.maxInt(i32);
        return if (x == y) i < j else x < y;
    }
};
const Commit = struct {
    element: c.Id,
    lane: usize,
    id: Str,
    tag: ?Str = null,
    picked: bool = false,
    peer: ?usize = null,

    glyph: Str = "●",
    parents: [2]?usize = .{ null, null },
    source_parent: ?Str = null,
};
fn join(g: *Grid, live: []bool, lanes: []const c.Id, y: usize, parent: usize, peer: usize, merge: bool) void {
    const lo = 2 * @min(parent, peer);
    const hi = 2 * @max(parent, peer);
    const shapes = [_]Str{ "", "│", "│", "│", "─", "┘", "┐", "┤", "─", "└", "┌", "├", "─", "┴", "┬", "┼" };
    for (0..live.len * 2 - 1) |x| {
        var bits: usize = 0;
        if (lo < x and x <= hi) bits |= 4;
        if (lo <= x and x < hi) bits |= 8;
        if (x == 2 * parent) {
            bits |= if (merge or live[parent]) @as(usize, 3) else 2;
        } else if (x == 2 * peer) {
            bits |= if (!merge) @as(usize, 1) else if (live[peer]) @as(usize, 3) else 2;
        } else if (x % 2 == 0 and live[x / 2]) {
            bits |= 3;
        }
        if (bits == 0) continue;
        const pass = bits == 15 and x != parent * 2 and x != peer * 2;
        const track = if (x % 2 == 0) lanes[x / 2] else c.Id.none;
        const owners = if (bits == 3) c.Owners{ .first = track } else c.Owners{ .first = g.owner, .second = if (pass) track else .none };
        g.shared(x, y, if (pass) "╪" else shapes[bits], .edge, owners);
    }
    live[parent] = true;
    live[peer] = merge;
}

pub const Model = struct { branches: []const Branch, commits: []const Commit, reverse_rows: bool };

pub fn parse(ctx: *c.Parser, lines: []const Str, opts: Str) c.Err!Model {
    const dir_tok = trim(opts);
    const reverse_rows = if (dir_tok.len == 0 or c.oneOf(dir_tok, "LR TB TD"))
        false
    else if (c.ieq(dir_tok, "BT"))
        true
    else
        return bad;
    const a = ctx.a;
    var branches: c.List(Branch) = .empty;
    if (ctx.limits.max_git_branches == 0) return error.LimitGitBranches;
    const main_token = if (ctx.index.range(ctx.main_branch) != null) ctx.main_branch else if (ctx.location) |header| ctx.index.source[header.start..header.end] else "";
    const main = try ctx.index.add(.branch, ctx.main_branch, main_token);
    try branches.append(a, .{ .element = main, .name = ctx.main_branch, .order = 0 });
    var commits: c.List(Commit) = .empty;
    var lane: usize = 0;
    var auto: usize = 0;

    for (lines) |line| {
        try ctx.locate(line);
        const cmd, const rest = c.word(line);
        var tail = rest;
        var peer: ?usize = null;
        if (c.oneOf(cmd, "branch checkout switch merge")) {
            const raw_name = try c.token(&tail);
            const name = try c.label(a, raw_name);
            if (name.len == 0) return bad;
            const idx = for (branches.items, 0..) |b, i| {
                if (eq(name, b.name)) break i;
            } else null;
            if (c.ieq(cmd, "branch")) {
                if (idx != null) return bad;
                var order: ?i32 = null;
                if (tail.len != 0) {
                    const kv = c.cut(tail, ":") orelse return bad;
                    if (!c.ieq(kv[0], "order")) return bad;
                    order = std.fmt.parseInt(i32, kv[1], 10) catch return bad;
                }
                if (branches.items.len >= ctx.limits.max_git_branches) return error.LimitGitBranches;
                const fork = branches.items[lane].head orelse branches.items[lane].fork;
                lane = branches.items.len;
                const element = try ctx.index.add(.branch, name, line);
                try branches.append(a, .{ .element = element, .name = name, .fork = fork, .order = order });
                continue;
            }
            const branch = idx orelse return ctx.unresolved(raw_name);
            try ctx.index.reference(branches.items[branch].element, raw_name);
            if (!c.ieq(cmd, "merge")) {
                if (tail.len > 0) return bad;
                lane = branch;
                continue;
            }
            peer = branch;
            if (peer.? == lane) return bad;
            if (branches.items[peer.?].head == null and branches.items[peer.?].fork == null) return bad;
            branches.items[peer.?].used = true;
        } else if (!c.oneOf(cmd, "commit cherry-pick")) return bad;
        var id: ?Str = null;
        var tag: ?Str = null;
        var glyph: Str = "●";
        var parent: ?Str = null;
        while (tail.len != 0) {
            const key, const val = c.cut(tail, ":") orelse return bad;
            if (!c.ieq(key, "type") and !starts(val, "\"")) return bad;
            tail = val;
            const value = try c.label(a, try c.token(&tail));
            if (c.ieq(key, "id")) id = value else if (c.ieq(key, "tag")) tag = value else if (c.ieq(key, "parent")) parent = value else if (c.ieq(key, "type")) {
                if (c.ieq(value, "REVERSE")) glyph = "⊗" else if (c.ieq(value, "HIGHLIGHT")) glyph = "◉" else if (!c.ieq(value, "NORMAL")) return bad;
            } else return bad;
        }
        const picked = c.ieq(cmd, "cherry-pick");
        if (parent != null and !picked) return bad;
        if (picked) {
            if (id == null or id.?.len == 0) return bad;
            for (commits.items) |prev| {
                if (prev.picked or prev.lane == lane or !eq(prev.id, id.?)) continue;
                if (parent) |key| {
                    if (prev.peer == null) return bad;
                    for (prev.parents) |idx| {
                        if (idx != null and eq(commits.items[idx.?].id, key)) break;
                    } else return bad;
                }
                try ctx.index.reference(prev.element, id.?);
                break;
            } else return ctx.unresolved(id.?);
        }
        if (id == null and peer == null) {
            id = try c.fmt(a, "c{d}", .{auto});
            auto += 1;
        }
        if (commits.items.len >= ctx.limits.max_git_commits) return error.LimitGitCommits;
        const head = branches.items[lane].head orelse branches.items[lane].fork;
        const other = if (peer) |idx| branches.items[idx].head orelse branches.items[idx].fork else null;
        branches.items[lane].head = commits.items.len;
        branches.items[lane].used = true;
        const element = try ctx.index.add(.commit, id orelse "", line);
        ctx.index.entries.items[element.index()].scope = branches.items[lane].name;
        try commits.append(a, .{ .element = element, .lane = lane, .id = id orelse "", .tag = tag, .picked = picked, .peer = peer, .glyph = glyph, .parents = .{ head, other }, .source_parent = parent });
    }
    if (commits.items.len == 0) return bad;
    return .{ .branches = branches.items, .commits = commits.items, .reverse_rows = reverse_rows };
}

pub fn layout(ctx: *Ctx, model: Model) c.Err!Grid {
    const a = ctx.a;
    const branches = model.branches;
    const commits = model.commits;
    const labels = try a.alloc([4]?Str, commits.len);
    var rows: usize = commits.len;
    for (commits) |it| if (it.peer != null) {
        rows += 1;
    };
    for (branches) |b| if (b.used and b.fork != null) {
        rows += 1;
    };
    // Remap visual lanes once, after resolving forks, names, merges and picks.
    const lanes = branches.len;
    const indices = try a.alloc(usize, lanes);
    for (indices, 0..) |*idx, i| idx.* = i;
    std.mem.sort(usize, indices, @as([]const Branch, branches), Branch.less);
    const visual = try a.alloc(usize, lanes);
    const tracks = try a.alloc(c.Id, lanes);
    for (indices, 0..) |idx, i| {
        visual[idx] = i;
        tracks[i] = branches[idx].element;
    }
    var max: usize = 1;
    for (commits, 0..) |it, i| {
        labels[i] = @splat(null);
        const branch = branches[it.lane];
        if (it.id.len > 0) {
            const id = it.id;
            labels[i][0] = if (it.source_parent) |key| try c.fmt(a, "⟲ {s} ← {s}", .{ id, key }) else if (it.picked) try c.fmt(a, "⟲ {s}", .{id}) else id;
        }
        if (branch.head == i) labels[i][1] = try c.fmt(a, "({s})", .{branch.name});
        if (it.tag) |t| labels[i][2] = try c.fmt(a, "[{s}]", .{t});
        if (it.peer) |p| labels[i][3] = try c.fmt(a, "⇐ {s}", .{branches[p].name});
        var size: usize = 0;
        for (labels[i]) |p| if (p) |s| {
            size += width(s) + 1;
        };
        max = @max(max, size -| 1);
    }

    var g = try Grid.init(ctx, lanes * 2 + max, rows);
    const live = try a.alloc(bool, lanes);
    @memset(live, false);
    var y: usize = 0;
    var i = commits.len;
    while (i > 0) {
        i -= 1;
        const it = commits[i];
        g.owner = it.element;
        const col = visual[it.lane];
        live[col] = true;
        for (live, 0..) |on, k| if (on) {
            g.owner = if (col == k) it.element else tracks[k];
            g.put(k * 2, y, if (col == k) it.glyph else "│", .edge);
        };
        var x = lanes * 2;
        for (labels[i], 0..) |p, k| if (p) |s| {
            g.owner = switch (k) {
                1 => branches[it.lane].element,
                3 => branches[it.peer.?].element,
                else => it.element,
            };
            g.write(x, y, s, if (k == 0) .text else .edgeLabel);
            x += width(s) + 1;
        };
        y += 1;
        if (it.peer) |peer| {
            g.owner = it.element;
            join(&g, live, tracks, y, col, visual[peer], true);
            y += 1;
        }
        if (i == 0) break;
        var j = lanes;
        while (j > 0) {
            j -= 1;
            const br = branches[j];
            if (br.used and br.fork == i - 1) {
                g.owner = br.element;
                join(&g, live, tracks, y, visual[commits[i - 1].lane], visual[j], false);
                y += 1;
            }
        }
    }
    if (model.reverse_rows) {
        var top: usize = 0;
        var bot: usize = g.h - 1;
        while (top < bot) : ({
            top += 1;
            bot -= 1;
        }) {
            for (0..g.w) |x| {
                const a_cell = g.at(x, top);
                const b_cell = g.at(x, bot);
                const tmp = a_cell.*;
                a_cell.* = b_cell.*;
                b_cell.* = tmp;
                if (a_cell.role == .edge) a_cell.stroke = a_cell.stroke.flipY();
                if (b_cell.role == .edge) b_cell.stroke = b_cell.stroke.flipY();
            }
        }
        if (top == bot) {
            for (0..g.w) |x| {
                const cell = g.at(x, top);
                if (cell.role == .edge) cell.stroke = cell.stroke.flipY();
            }
        }
    }
    return g;
}
