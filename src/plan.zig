//! Immutable, row-ordered instructions. Only the winning placement is copied:
//! glyph runs, literals and sorted sets of element IDs, never candidate cells.
const std = @import("std");
const c = @import("common.zig");
const Run = @import("run.zig").Run;
const Stroke = @import("stroke.zig").Stroke;
const Alloc = c.Alloc;
const Id = c.Id;
const Plan = @This();

pub const Size = extern struct { width: usize, height: usize };
pub const Point = extern struct { x: usize, y: usize };
pub const Rect = extern struct { x: usize, y: usize, width: usize, height: usize };
pub const Region = struct { rect: Rect, role: c.Role };
pub const Span = struct { start: usize, end: usize, role: c.Role, style: ?u32 };
pub const Line = struct { text: c.Str, spans: []const Span };

pub const Hits = struct {
    ids: []const Id = &.{},
    role: c.Role = .none,

    pub fn contains(self: Hits, id: Id) bool {
        return std.mem.indexOfScalar(Id, self.ids, id) != null;
    }
};

const Op = struct {
    // Exclusive grid coordinate. The previous instruction supplies the start.
    end: usize,
    literal: c.Str,
    ids: []const Id,
    style: u32,
    role: c.Role,
    stroke: Stroke,
    path_origin: bool,

    fn hits(op: Op) Hits {
        return .{ .ids = op.ids, .role = op.role };
    }
};

const Row = struct { ops: []const Op, painted: usize };
size: Size,
rows: []const Row,
output_bytes: usize,
span_count: usize,

fn sameStyle(a: Op, b: Op) bool {
    return a.role == b.role and a.style == b.style;
}

fn sameRun(a: c.Cell, b: c.Cell) bool {
    return a.stroke == b.stroke and a.role == b.role and a.style_idx == b.style_idx and a.owners.same(b.owners) and a.path_origin == b.path_origin;
}

fn ownerCount(set: c.Owners) usize {
    if (set.first == .none) return 0;
    if (set.second == .none) return 1;
    var count: usize = 2;
    var next = set.more;
    while (next) |link| : (next = link.next) count += 1;
    return count;
}

fn byId(_: void, a: Id, b: Id) bool {
    return a.index() < b.index();
}

// Route order can differ from declaration order. Return a compact slice;
// no hit record retains the solver's linked list or borrows a scratch arena.
fn copyOwners(set: c.Owners, buf: []Id) []const Id {
    if (set.first == .none) return &.{};
    buf[0] = set.first;
    if (set.second == .none) return buf[0..1];
    buf[1] = set.second;
    if (byId({}, buf[1], buf[0])) std.mem.swap(Id, &buf[0], &buf[1]);
    if (set.more == null) return buf[0..2];
    var n: usize = 2;
    var next = set.more;
    while (next) |link| : (next = link.next) {
        buf[n] = link.id;
        n += 1;
    }
    std.mem.sort(Id, buf[0..n], {}, byId);
    return buf[0..n];
}

pub fn freeze(a: Alloc, g: c.Grid, work: *const c.Work) !Plan {
    var count: usize = 0;
    var nbytes: usize = 0;
    var nids: usize = 0;
    for (0..g.h) |y| {
        if (y & 63 == 0) try work.check();
        const cells = g.cells[y * g.w ..][0..g.w];
        var x: usize = 0;
        while (x < g.w) {
            const start = x;
            const cell = &cells[start];
            count += 1;
            nids += ownerCount(cell.owners);
            const end = @min(g.w, start +| std.math.maxInt(@FieldType(c.Cell, "run_length")));
            while (true) {
                nbytes += cells[x].literal.len;
                x += 1;
                if (x == end or !sameRun(cell.*, cells[x])) break;
            }
            cell.run_length = @intCast(x - start);
        }
    }
    // Reserve the largest arrays first. The arena can usually fit the small
    // literals and index tables in the tail of the instruction allocation.
    const ops = try a.alloc(Op, count);
    const rows = try a.alloc(Row, g.h);
    var ids = try a.alloc(Id, nids);
    const bytes = try a.alloc(u8, nbytes);
    var cursor: usize = 0;
    var pos: usize = 0;
    var output: usize = 0;
    var spans: usize = 0;
    for (rows, 0..) |*row, y| {
        if (y & 63 == 0) try work.check();
        const cells = g.cells[y * g.w ..][0..g.w];
        const first = cursor;
        var painted = first;
        var last_bytes = output;
        var last_spans = spans;
        var x: usize = 0;
        while (x < g.w) {
            const cell = cells[x];
            const from = pos;
            const start = x;
            x += cell.run_length;
            if (cell.role != .none and cell.stroke.hasBytes()) {
                for (cells[start..x]) |part| {
                    if (part.literal.len == 1) {
                        bytes[pos] = part.literal[0];
                    } else @memcpy(bytes[pos..][0..part.literal.len], part.literal);
                    pos += part.literal.len;
                }
            }
            const owners = copyOwners(cell.owners, ids);
            ids = ids[owners.len..];
            ops[cursor] = .{
                .end = x,
                .literal = bytes[from..pos],
                .ids = owners,
                .style = cell.style_idx,
                .role = cell.role,
                .stroke = cell.stroke,
                .path_origin = cell.path_origin,
            };
            if (cursor == first or !sameStyle(ops[cursor], ops[cursor - 1])) spans += 1;
            cursor += 1;
            if (cell.role == .none) {
                output += x - start;
            } else {
                output += if (cell.stroke.hasBytes()) pos - from else (x - start) * 3;
                painted = cursor;
                last_bytes = output;
                last_spans = spans;
            }
        }
        // Implicit trailing spaces still have geometry but no bytes or spans.
        output = last_bytes;
        spans = last_spans;
        row.* = .{ .ops = ops[first..cursor], .painted = painted - first };
    }
    return .{ .size = .{ .width = g.w, .height = g.h }, .rows = rows, .output_bytes = output, .span_count = spans };
}

pub fn hitTest(plan: *const Plan, point: Point) Hits {
    const op = plan.lookup(point) orelse return .{};
    return op.hits();
}

fn lookup(plan: *const Plan, point: Point) ?*const Op {
    if (point.y >= plan.rows.len or point.x >= plan.size.width) return null;
    const ops = plan.rows[point.y].ops;
    var lo: usize = 0;
    var hi = ops.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        if (ops[mid].end <= point.x) lo = mid + 1 else hi = mid;
    }
    return &ops[lo];
}

pub const Regions = struct {
    rows: []const Row,
    id: Id,
    y: usize = 0,
    index: usize = 0,

    pub fn next(it: *Regions) ?Region {
        while (it.y < it.rows.len) : (it.y += 1) {
            const ops = it.rows[it.y].ops;
            while (it.index < ops.len) {
                const i = it.index;
                const op = ops[i];
                it.index += 1;
                if (!op.hits().contains(it.id)) continue;
                const x = if (i == 0) 0 else ops[i - 1].end;
                return .{ .rect = .{ .x = x, .y = it.y, .width = op.end - x, .height = 1 }, .role = op.role };
            }
            it.index = 0;
        }
        return null;
    }
};

pub fn regions(plan: *const Plan, id: Id) Regions {
    return .{ .rows = plan.rows, .id = id };
}

pub const Segment = extern struct { from: Point, to: Point };

/// Walk the selected wire, not the rendered bytes. A label may hide a
/// horizontal segment; a key may show a sample that is not a segment.
/// Membership determines which arm of a shared junction to take.
pub const Segments = struct {
    plan: *const Plan,
    id: Id,
    ends: [2]Id,
    current: ?Point = null,
    direction: u2 = 0,
    remaining: usize = 0,
    started: bool = false,

    fn step(pt: Point, d: u2) Point {
        return switch (d) {
            0 => .{ .x = pt.x +% 1, .y = pt.y },
            1 => .{ .x = pt.x, .y = pt.y +% 1 },
            2 => .{ .x = pt.x -% 1, .y = pt.y },
            3 => .{ .x = pt.x, .y = pt.y -% 1 },
        };
    }

    fn mask(it: Segments, pt: Point) u4 {
        const op = it.plan.lookup(pt) orelse return 0;
        if (op.role != .edge and op.role != .border and op.stroke != .under_label) return 0;
        if (!op.hits().contains(it.id)) return 0;
        return op.stroke.arms(op.role == .border);
    }

    fn adjacent(it: Segments, pt: Point) u4 {
        var arms = it.mask(pt);
        var links: u4 = 0;
        while (arms != 0) : (arms &= arms - 1) {
            const d: u2 = @intCast(@ctz(arms));
            if (it.mask(step(pt, d)) & (@as(u4, 1) << (d ^ 2)) != 0) links |= @as(u4, 1) << d;
        }
        return links;
    }

    fn begin(it: *Segments) void {
        it.started = true;
        var best: i8 = -2;
        var isolated: ?Point = null;
        var owned = it.plan.regions(it.id);
        while (owned.next()) |region| {
            const r = region.rect;
            for (r.x..r.x + r.width) |x| {
                const pt = Point{ .x = x, .y = r.y };
                const links = it.adjacent(pt);
                if (links == 0 and it.mask(pt) != 0) isolated = pt;
                if (@popCount(links) != 1) continue;
                const d: u2 = @intCast(@ctz(links));
                if (it.plan.lookup(pt).?.path_origin) {
                    it.current = pt;
                    it.direction = d;
                    return;
                }
                const neighbor = it.plan.hitTest(step(pt, d ^ 2));
                const score = @as(i8, @intFromBool(neighbor.contains(it.ends[0]))) - @as(i8, @intFromBool(neighbor.contains(it.ends[1])));
                if (score <= best) continue;
                it.current = pt;
                it.direction = d;
                best = score;
                if (best == 1) return;
            }
        }
        if (it.current == null and isolated != null) {
            it.current = isolated;
            it.remaining = 0;
        }
    }

    pub fn next(it: *Segments) ?Segment {
        if (!it.started) it.begin();
        const start = it.current orelse return null;
        if (it.remaining == 0) {
            it.current = null;
            return .{ .from = start, .to = start };
        }
        var pt = start;
        const d = it.direction;
        while (it.remaining > 0) {
            it.remaining -= 1;
            pt = step(pt, d);
            const links = it.adjacent(pt) & ~(@as(u4, 1) << (d ^ 2));
            if (links & (@as(u4, 1) << d) != 0) continue;
            if (@popCount(links) == 1) {
                it.current = pt;
                it.direction = @intCast(@ctz(links));
            } else it.current = null;
            return .{ .from = start, .to = pt };
        }
        it.current = null;
        return null;
    }
};

pub fn segments(plan: *const Plan, id: Id, elements: []const c.source_map.Element) ?Segments {
    const element = elements[id.index()];
    const rel = element.relation orelse return null;
    if (element.representative != .none) return null;
    var ends = rel.ends;
    for (&ends) |*end| {
        const rep = elements[end.index()].representative;
        if (rep != .none) end.* = rep;
    }
    return .{ .id = id, .plan = plan, .ends = ends, .remaining = plan.size.width * plan.size.height };
}

/// Emit text and style spans in one pass, with no per-row allocation. Grid
/// coordinates count cells; span offsets are relative to the UTF-8 row.
pub fn rasterize(plan: *const Plan, a: Alloc, run: Run) ![]const Line {
    if (plan.output_bytes > run.limits.max_output_bytes) return c.limit;
    var spans = try a.alloc(Span, plan.span_count);
    const lines = try a.alloc(Line, plan.rows.len);
    var text = try a.alloc(u8, plan.output_bytes);

    for (plan.rows, lines) |row, *line| {
        if (run.cancelled()) return c.limit;
        var pos: usize = 0;
        var ns: usize = 0;
        var x: usize = 0;
        for (row.ops[0..row.painted], 0..) |op, i| {
            const start = pos;
            if (op.role == .none) {
                @memset(text[pos..][0 .. op.end - x], ' ');
                pos += op.end - x;
            } else if (op.stroke.hasBytes()) {
                @memcpy(text[pos..][0..op.literal.len], op.literal);
                pos += op.literal.len;
            } else {
                const glyph = op.stroke.glyph();
                for (x..op.end) |_| {
                    @memcpy(text[pos..][0..glyph.len], glyph);
                    pos += glyph.len;
                }
            }
            x = op.end;
            if (i == 0 or !sameStyle(op, row.ops[i - 1])) {
                spans[ns] = .{ .start = start, .end = pos, .role = op.role, .style = if (op.style == c.Cell.no_style) null else op.style };
                ns += 1;
            } else spans[ns - 1].end = pos;
        }
        line.* = .{ .text = text[0..pos], .spans = spans[0..ns] };
        spans = spans[ns..];
        text = text[pos..];
    }
    std.debug.assert(spans.len == 0 and text.len == 0);
    return lines;
}
