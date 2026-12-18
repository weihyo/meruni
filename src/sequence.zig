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

const Person = struct {
    element: c.Id,
    id: Str,
    name: Str,

    declared: bool,
    tag: Str = "",

    created: ?usize = null,
    destroyed: ?usize = null,
};
const End = enum {
    arrow,
    open,
    half,
    cross,
    fn glyph(self: End, left: bool) Str {
        return switch (self) {
            .cross => "×",
            .arrow => if (left) "◄" else "▶",
            .open => if (left) "<" else ">",
            .half => if (left) "(" else ")",
        };
    }
};
const Activation = struct { who: usize, start: usize, end: ?usize = null };
const Item = struct {
    kind: enum { message, over, left, right, divider } = .message,
    from: usize = 0,
    to: usize = 0,
    text: Str = "",
    dashed: bool = false,
    tip: End = .arrow,
    bidirectional: bool = false,
    socket_from: bool = false,
    socket_to: bool = false,
    style: ?u32 = null,
    element: c.Id = .none,
    fn row(it: Item, y: usize, end: bool) usize {
        if (it.kind != .message) return y;
        if (it.from == it.to) return y + if (end) @as(usize, 2) else 0;
        return y + @as(usize, @intFromBool(it.text.len != 0));
    }
    fn note(it: Item, p: []const Position) [2]usize {
        const x = p[it.from].x;
        const gap = p[it.to].x - x;
        const w = width(it.text) + 4;
        if (it.kind == .left) return .{ x -| (w + 1), w };
        if (it.kind == .right) return .{ x + 2, w };
        const nw = @max(w, gap + 5);
        return .{ (x + gap / 2) -| nw / 2, nw };
    }
};
const Chart = struct {
    a: c.Alloc,
    limits: c.Limits,
    parser: *c.Parser,
    people: c.List(Person) = .empty,
    items: c.List(Item) = .empty,
    activations: c.List(Activation) = .empty,
    fn person(self: *Chart, id: Str, alias: ?Str) !usize {
        if (!c.id(id)) return bad;
        const name = alias orelse id;
        if (name.len == 0) return bad;

        for (self.people.items, 0..) |*p, i| if (eq(p.id, id)) {
            try self.parser.index.reference(p.element, id);
            if (alias != null) {
                if (p.declared and !eq(p.name, name)) return bad;
                p.name = name;

                p.declared = true;
            }
            return i;
        };
        if (self.people.items.len >= self.limits.max_participants) return error.LimitParticipants;
        const element = try self.parser.index.add(.participant, id, id);
        try self.people.append(self.a, .{ .element = element, .id = id, .name = name, .declared = alias != null });
        return self.people.items.len - 1;
    }
    fn change(self: *Chart, who: usize, idx: usize, on: bool) !void {
        if (on) {
            if (self.activations.items.len >= self.limits.max_activations) return error.LimitActivations;
            return self.activations.append(self.a, .{ .who = who, .start = idx });
        }
        var i = self.activations.items.len;
        while (i > 0) {
            i -= 1;
            const v = &self.activations.items[i];
            if (v.who == who and v.end == null) {
                v.end = idx;
                return;
            }
        }
        return bad;
    }

    fn declare(self: *Chart, cmd: Str, rest: Str) !usize {
        var kind: Str = if (c.ieq(cmd, "actor")) "actor" else "";
        var raw = rest;
        var alias: ?Str = null;
        if (c.find(rest, "@{")) |at| {
            const end = std.mem.findScalarLast(u8, rest, '}') orelse return bad;
            if (end <= at) return bad;
            const meta = try object(self.a, rest[at + 1 .. end + 1]);
            if (meta.get("type")) |v| {
                kind = try string(v);
                if (!c.oneOf(kind, "actor participant boundary control entity database collections queue")) return bad;
            }
            if (meta.get("alias")) |v| alias = try string(v);
            if (meta.count() != @as(usize, @intFromBool(meta.contains("type"))) + @as(usize, @intFromBool(meta.contains("alias")))) return bad;
            raw = trim(rest[0..at]);
            const tail = trim(rest[end + 1 ..]);
            if (tail.len != 0) {
                if (!starts(tail, "as ")) return bad;
                alias = trim(tail[3..]);
            }
        } else if (c.cut(rest, " as ")) |parts| {
            raw = parts[0];
            alias = parts[1];
        }
        const name = try c.label(self.a, alias orelse raw);
        if (name.len == 0) return bad;
        const tag = if (kind.len == 0 or c.ieq(kind, "participant")) "" else try c.fmt(self.a, "«{s}»", .{kind});
        const i = try self.person(raw, name);
        const p = &self.people.items[i];
        try self.parser.index.reference(p.element, rest);
        if (p.tag.len != 0 and !eq(p.tag, tag)) return bad;
        p.tag = tag;

        return i;
    }

    fn object(a: c.Alloc, raw: Str) !std.json.ObjectMap {
        const value = std.json.parseFromSliceLeaky(std.json.Value, a, raw, .{}) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return bad,
        };
        if (value != .object) return bad;
        return value.object;
    }

    fn string(v: std.json.Value) !Str {
        if (v != .string or v.string.len == 0) return bad;
        // JSON escapes are decoded after source validation. Validate the resulting text too.
        var it = (std.unicode.Utf8View.init(v.string) catch return bad).iterator();
        while (it.nextCodepoint()) |cp| if (@import("width.zig").forbidden(cp)) return error.UnsupportedWidth;
        return v.string;
    }

    fn read(self: *Chart, lines: []const Str) !void {
        const Block = struct { kind: Str, start: usize, members: c.List(Str) = .empty };
        var depth: c.List(Block) = .empty;
        var auto = false;
        var next_num: usize = 1;
        var step: usize = 1;
        for (lines) |s| {
            try self.parser.locate(s);
            const cmd, const rest = c.word(s);
            const idx = self.items.items.len;
            var it = Item{};
            if (c.oneOf(cmd, "participant actor")) {
                const i = try self.declare(cmd, rest);
                for (depth.items) |*block| if (c.ieq(block.kind, "box")) {
                    try block.members.append(self.a, self.people.items[i].name);
                };
                continue;
            } else if (c.ieq(cmd, "create")) {
                const kind, const decl = c.word(rest);
                if (!c.oneOf(kind, "actor participant")) return bad;
                const who = try self.declare(kind, decl);
                if (self.people.items[who].created != null) return bad;
                for (self.items.items) |old| if (old.kind == .message and (old.from == who or old.to == who)) return bad;
                self.people.items[who].created = idx;
                it.kind = .divider;
                it.text = try c.fmt(self.a, "create {s}", .{self.people.items[who].name});
            } else if (c.ieq(cmd, "destroy")) {
                const who = for (self.people.items, 0..) |p, i| {
                    if (eq(p.id, rest)) break i;
                } else return bad;
                try self.parser.index.reference(self.people.items[who].element, rest);
                if (self.people.items[who].destroyed != null) return bad;
                self.people.items[who].destroyed = idx;
                it.kind = .divider;
                it.text = try c.fmt(self.a, "destroy {s}", .{self.people.items[who].name});
            } else if (c.ieq(cmd, "links")) {
                const id, const raw = c.cut(rest, ":") orelse return bad;
                const person_idx = try self.person(id, null);
                const entries = try object(self.a, raw);
                if (entries.count() == 0) return bad;
                for (entries.keys(), entries.values()) |name, value| {
                    if (self.items.items.len >= self.limits.max_sequence_items) return error.LimitSequenceItems;
                    const url = try string(value);
                    try self.parser.checkLink(url);
                    const style: u32 = @intCast(self.parser.styles.items.len);
                    try self.parser.styles.append(self.a, .{ .id = "", .href = url });
                    try self.items.append(self.a, .{ .kind = .over, .element = try self.parser.index.add(.note, name, s), .from = person_idx, .to = person_idx, .text = try string(.{ .string = name }), .style = style });
                }
                continue;
            } else if (c.ieq(cmd, "autonumber")) {
                if (rest.len == 0) {
                    auto = true;
                } else if (c.ieq(rest, "off")) {
                    auto = false;
                } else {
                    const p1, const after1 = c.word(rest);
                    const start = std.fmt.parseInt(usize, p1, 10) catch return bad;
                    var inc: usize = 1;
                    if (after1.len != 0) {
                        const p2, const after2 = c.word(after1);
                        if (after2.len != 0) return bad;
                        inc = std.fmt.parseInt(usize, p2, 10) catch return bad;
                        if (inc == 0) return bad;
                    }
                    auto = true;
                    next_num = start;
                    step = inc;
                }
                continue;
            } else if (c.oneOf(cmd, "activate deactivate")) {
                if (idx == 0) return bad;
                for (self.people.items, 0..) |p, i| {
                    if (eq(p.id, rest)) {
                        try self.parser.index.reference(p.element, rest);
                        try self.change(i, idx - 1, c.ieq(cmd, "activate"));
                        break;
                    }
                } else return bad;
                continue;
            } else if (c.ieq(cmd, "note")) {
                const anchor, const msg = c.cut(rest, ":") orelse return bad;
                const side, const targets = c.word(anchor);
                if (c.ieq(side, "over")) {
                    const ids = c.cut(targets, ",") orelse [2]Str{ targets, targets };
                    const l = try self.person(ids[0], null);
                    const r = try self.person(ids[1], null);
                    it.from = @min(l, r);
                    it.to = @max(l, r);
                    it.kind = .over;
                } else {
                    const of, const key = c.word(targets);
                    if (!c.ieq(of, "of") or !c.oneOf(side, "left right")) return bad;
                    it.from = try self.person(key, null);
                    it.to = it.from;
                    it.kind = if (c.ieq(side, "left")) .left else .right;
                }
                it.text = try c.decode(self.a, msg);
                if (width(it.text) == 0) return bad;
            } else if (c.oneOf(cmd, "loop alt opt par critical break rect box end else and option")) {
                if (c.ieq(cmd, "end")) {
                    if (rest.len != 0) return bad;
                    const block = depth.pop() orelse return bad;
                    if (block.members.items.len > 0) {
                        const title = &self.items.items[block.start].text;
                        title.* = try c.fmt(self.a, "{s}: {s}", .{ title.*, try std.mem.join(self.a, ", ", block.members.items) });
                    }
                } else if (c.oneOf(cmd, "else and option")) {
                    const top = depth.getLastOrNull() orelse return bad;
                    if (!c.ieq(top.kind, if (c.ieq(cmd, "else")) "alt" else if (c.ieq(cmd, "and")) "par" else "critical")) return bad;
                } else {
                    try depth.append(self.a, .{ .kind = cmd, .start = idx });
                }
                it.kind = .divider;
                it.text = try c.decode(self.a, s);
            } else {
                const head, const msg = c.cut(s, ":") orelse [2]Str{ s, "" };
                outer: for (head, 0..) |b, i| {
                    if (b != '-' and b != '<') continue;
                    for ([_]Str{ "<<-->>", "<<->>", "-->>", "->>", "--x", "-x", "--)", "-)", "-->", "->" }) |op| {
                        if (!starts(head[i..], op)) continue;
                        const dest = trim(head[i + op.len ..]);
                        const unmarked = std.mem.trimStart(u8, dest, "+-");
                        const marks = dest[0 .. dest.len - unmarked.len];
                        if ((c.ends(op, "x") or c.ends(op, ")")) and marks.len != 0) continue;
                        if (marks.len > 1 and !eq(marks, "+-") and !eq(marks, "-+")) return bad;
                        var left = trim(head[0..i]);
                        var key = trim(unmarked);
                        it.socket_from = c.ends(left, "()");
                        it.socket_to = starts(key, "()");
                        if (it.socket_from) left = trim(left[0 .. left.len - 2]);
                        if (it.socket_to) key = trim(key[2..]);
                        it.from = try self.person(left, null);
                        it.to = try self.person(key, null);
                        it.bidirectional = starts(op, "<<");
                        it.dashed = c.find(op, "--") != null;
                        it.tip = if (c.ends(op, "x")) .cross else if (c.ends(op, ")")) .half else if (c.ends(op, ">>")) .arrow else .open;
                        if (c.find(marks, "+") != null) try self.change(it.to, idx, true);
                        if (c.find(marks, "-") != null) try self.change(it.from, idx, false);
                        break :outer;
                    }
                } else return bad;
                it.text = try c.decode(self.a, msg);
                if (it.text.len != 0 and width(it.text) == 0) return bad;
                if (auto) {
                    it.text = trim(try c.fmt(self.a, "{d}. {s}", .{ next_num, it.text }));
                    next_num = std.math.add(usize, next_num, step) catch return bad;
                }
            }
            if (idx >= self.limits.max_sequence_items) return error.LimitSequenceItems;
            it.element = switch (it.kind) {
                .message => try self.parser.index.edge(.message, s, .{
                    .ends = .{ self.people.items[it.from].element, self.people.items[it.to].element },
                    .marks = .{ if (it.bidirectional) @tagName(it.tip) else "none", @tagName(it.tip) },
                }),
                .divider => try self.parser.index.add(.divider, cmd, s),
                else => try self.parser.index.add(.note, "", s),
            };
            try self.items.append(self.a, it);
        }
        if (depth.items.len > 0 or self.people.items.len == 0) return bad;
        for (self.people.items, 0..) |p, i| {
            if (p.created) |idx| {
                if (idx + 1 >= self.items.items.len) return bad;
                const first = self.items.items[idx + 1];
                if (first.kind != .message or first.to != i) return bad;
                for (self.activations.items) |act| if (act.who == i and act.start <= idx) return bad;
            }
            if (p.destroyed) |idx| {
                if (idx + 1 >= self.items.items.len) return bad;
                const last = self.items.items[idx + 1];
                if (last.kind != .message or (last.from != i and last.to != i)) return bad;
                for (self.items.items[idx + 2 ..]) |later| if (later.kind != .divider and (later.from == i or later.to == i)) return bad;
                for (self.activations.items) |act| {
                    if (act.who != i) continue;
                    if (act.start >= idx + 1) return bad;
                    if (act.end) |end_idx| if (end_idx > idx + 1) return bad;
                }
            }
        }
    }
};
fn need(p: []Position, l: usize, r: usize, w: usize) void {
    const extra = w -| (p[r].x - p[l].x);
    for (p[r..]) |*person| person.x += extra;
}

pub const Model = struct {
    people: []const Person,
    items: []const Item,
    activations: []const Activation,

    fn active(self: Model, rows: []const usize, i: usize, y: usize) bool {
        for (self.activations) |v| {
            if (v.who != i or y < self.items[v.start].row(rows[v.start], false)) continue;
            if (v.end == null or y <= self.items[v.end.?].row(rows[v.end.?], true)) return true;
        }
        return false;
    }
};

pub fn parse(ctx: *c.Parser, lines: []const Str) c.Err!Model {
    var chart = Chart{ .a = ctx.a, .limits = ctx.limits, .parser = ctx };
    try chart.read(lines);
    return .{ .people = chart.people.items, .items = chart.items.items, .activations = chart.activations.items };
}

const Position = struct { x: usize, w: usize };

pub fn layout(ctx: *Ctx, chart: Model) c.Err!Grid {
    const p = try ctx.a.alloc(Position, chart.people.len);
    const items = chart.items;
    var start: usize = 0;
    for (p, chart.people) |*person, data| {
        person.w = @max(width(data.name), width(data.tag)) + 4;
        person.x = start + person.w / 2;
        start += person.w + 1;
    }
    for (1..p.len) |d| for (items) |it| {
        const l = @min(it.from, it.to);
        const r = @max(it.from, it.to);
        const w = width(it.text);
        if (l != r) {
            if (r - l == d) need(p, l, r, if (it.kind == .message) @max(w + 2, 4 + @as(usize, @intFromBool(it.socket_from)) + @as(usize, @intFromBool(it.socket_to))) else w -| 1);
        } else if (d == 1 and it.kind != .divider) {
            const gap = if (it.kind == .over) (w + 5) / 2 + 2 else w + 7;
            if (l > 0 and (it.kind == .left or it.kind == .over)) need(p, l - 1, l, gap);
            if (l + 1 < p.len and it.kind != .left) need(p, l, l + 1, gap);
        }
    };
    for (items) |it| {
        if (it.kind == .left and it.from == 0) {
            const pad = (width(it.text) + 5) -| p[0].x;
            for (p) |*person| person.x += pad;
        } else if (it.kind == .over and it.to + 1 < p.len) {
            const box = it.note(p);
            if (box[0] + box[1] >= p[it.to + 1].x) {
                const gap = p[it.to].x - p[it.from].x;
                const pad = (box[1] / 2) -| (p[it.from].x + gap / 2);
                for (p) |*person| person.x += pad;
                const shifted = it.note(p);
                const reach = shifted[0] + shifted[1] + 2;
                if (reach > p[it.to + 1].x) {
                    const extra = reach - p[it.to + 1].x;
                    for (p[it.to + 1 ..]) |*person| person.x += extra;
                }
            }
        }
    }
    const last = p[p.len - 1];
    var w = last.x + (last.w + 1) / 2;
    var divider: usize = 0;
    const header: usize = for (chart.people) |person| {
        if (person.tag.len != 0) break 4;
    } else 3;
    var foot: usize = header + 1;
    const rows = try ctx.a.alloc(usize, items.len);
    for (items, rows) |it, *y| {
        y.* = foot;
        const tw = width(it.text);
        switch (it.kind) {
            .message => if (it.from == it.to) {
                w = @max(w, p[it.from].x + if (tw == 0) @as(usize, 4) else tw + 5);
                foot += 4;
            } else {
                foot += 2 + @as(usize, @intFromBool(it.text.len > 0));
            },
            .divider => {
                divider = @max(divider, tw + 4);
                foot += 2;
            },
            else => {
                const box = it.note(p);
                w = @max(w, box[0] + box[1]);
                foot += 4;
            },
        }
    }
    if (divider > 0) w = @max(w + 1, divider);
    var g = try Grid.init(ctx, w, foot + header);
    for (p, chart.people, 0..) |person, data, i| {
        g.owner = data.element;
        const mid = person.x;
        const left = mid - person.w / 2;
        for ([_]usize{ 0, foot }) |y| {
            g.claim(left, y, person.w, header);
            g.frame(left, y, person.w, header, .rect);
            if (data.tag.len != 0) g.write(left + (person.w - width(data.tag)) / 2, y + 1, data.tag, .text);
            g.write(left + (person.w - width(data.name)) / 2, y + header - 2, data.name, .text);
        }
        if (data.created == null) g.put(mid, header - 1, "┬", .border);
        if (data.destroyed == null) g.put(mid, foot, "┴", .border);
        const begin = if (data.created) |j| rows[j] + 1 else header;
        const stop = if (data.destroyed) |j| items[j + 1].row(rows[j + 1], true) + 1 else foot;
        if (begin > stop) return bad;
        for (begin..stop) |y| g.put(mid, y, if (chart.active(rows, i, y)) "║" else "│", .edge);
    }
    for (items, rows) |it, y| {
        g.owner = it.element;
        if (it.kind == .divider) {
            g.line(0, w, y, "─", .edge);
            g.write(2, y, try c.fmt(ctx.a, " {s} ", .{it.text}), .edgeLabel);
            continue;
        }
        if (it.kind != .message) {
            const box = it.note(p);
            g.line(box[0], box[0] + box[1], y + 1, " ", .none);
            g.claim(box[0], y, box[1], 3);
            g.node(box[0], y, box[1], it.text);
            if (it.style) |style| g.applyStyle(style, box[0], y, box[1], 3);
            continue;
        }
        const a = p[it.from].x;
        const b = p[it.to].x;
        const stroke: Str = if (it.dashed) "╌" else "─";
        const tw = width(it.text);
        if (a == b) {
            g.put(a, y, if (chart.active(rows, it.from, y)) "╟" else "├", .edge);
            g.at(a, y).path_origin = true;
            g.line(a + 1, a + 3, y, stroke, .edge);
            g.put(a + 3, y, "╮", .edge);
            g.put(a + 3, y + 1, "│", .edge);
            if (it.bidirectional) g.put(a + @as(usize, if (it.socket_from) 2 else 1), y, "◄", .edge);
            if (it.socket_from) g.put(a + 1, y, "○", .edge);
            if (it.socket_to) g.put(a + 2, y + 2, "○", .edge);
            g.put(a + 1, y + 2, it.tip.glyph(true), .edge);
            if (!it.socket_to) g.put(a + 2, y + 2, stroke, .edge);
            g.put(a + 3, y + 2, "╯", .edge);
            g.write(a + 5, y + 1, it.text, .text);
        } else {
            const l = @min(a, b);
            const r = @max(a, b);
            const row = it.row(y, false);
            g.write(l + (r - l - tw + 1) / 2, y, it.text, .text);
            // A message passes through other lifelines, never joins them.
            // Do not invent a crossing before creation or after destruction.
            for (l + 1..r) |x| {
                const prior = g.at(x, row).stroke;
                const next = if (prior == .active) @as(Str, "╫") else if (prior == .vertical) "╪" else stroke;
                g.put(x, row, next, .edge);
            }
            const on = chart.active(rows, it.from, row);
            g.put(a, row, if (a > b) (if (on) @as(Str, "╢") else "┤") else if (on) "╟" else "├", .edge);
            if (it.bidirectional) {
                const src_offset: usize = if (it.socket_from) 2 else 1;
                g.put(if (a > b) a - src_offset else a + src_offset, row, it.tip.glyph(a < b), .edge);
            }
            if (it.socket_from) g.put(if (a > b) a - 1 else a + 1, row, "○", .edge);
            if (it.socket_to) g.put(if (a > b) b + 1 else b - 1, row, "○", .edge);
            const offset: usize = if (it.socket_to) 2 else 1;
            g.put(if (a > b) b + offset else b - offset, row, it.tip.glyph(a > b), .edge);
        }
    }
    return g;
}
