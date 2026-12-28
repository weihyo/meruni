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
const paths = @import("paths.zig");
const Dir = @import("route.zig").Dir;
const Entity = struct {
    element: c.Id,
    id: Str,
    name: Str,
    kind: Str = "",
    generic: Str = "",
    scope: Str = "",
    group: usize = 0,
    frame: ?usize = null,

    notes: c.List(Str) = .empty,
    fields: c.List(Str) = .empty,
    methods: c.List(Str) = .empty,
    declared: bool = false,

    fn member(self: *Entity, a: c.Alloc, s: Str, er: bool, max_members: usize) !void {
        if (s.len == 0 or c.any(s, "{}") != null) return bad;
        if (er) {
            const quote_idx = c.find(s, "\"") orelse s.len;
            const raw = trim(s[0..quote_idx]);
            const typ, const rest = c.word(raw);
            const key, const tags = c.word(rest);
            if (typ.len == 0 or !c.id(key)) return bad;
            if (tags.len > 0) {
                var it = std.mem.tokenizeAny(u8, tags, ", ");
                while (it.next()) |t| if (!c.oneOf(t, "PK UK FK")) return bad;
            }
            if (self.fields.items.len >= max_members) return error.LimitBoxMembers;
            const clean_raw = if (c.any(raw, "\t") != null) blk: {
                var out: c.List(u8) = .empty;
                var prev_space = false;
                for (raw) |ch| {
                    if (ch == ' ' or ch == '\t') {
                        if (!prev_space) try out.append(a, ' ');
                        prev_space = true;
                    } else {
                        try out.append(a, ch);
                        prev_space = false;
                    }
                }
                break :blk try c.decode(a, out.items);
            } else try c.decode(a, raw);
            const suffix = trim(s[quote_idx..]);
            if (suffix.len > 0 and (suffix.len < 2 or !c.ends(suffix, "\"") or c.find(c.unquote(suffix), "\"") != null)) return bad;
            try self.fields.append(a, if (suffix.len == 0) clean_raw else try c.fmt(a, "{s} \"{s}\"", .{ clean_raw, try c.label(a, suffix) }));
        } else if (starts(s, "<<") and c.ends(s, ">>")) {
            if (self.kind.len > 0 or s.len <= 4) return bad;
            const stereo = try c.decode(a, s[2 .. s.len - 2]);
            if (stereo.len == 0) return bad;
            self.kind = try c.fmt(a, "«{s}»", .{stereo});
        } else {
            if (self.fields.items.len + self.methods.items.len >= max_members) return error.LimitBoxMembers;
            const paren = c.find(s, "(");
            const close = std.mem.findScalarLast(u8, s, ')');
            if ((paren == null) != (close == null) or (paren != null and paren.? > close.?)) return bad;
            const section = if (paren != null) &self.methods else &self.fields;
            try section.append(a, try generics(a, try c.decode(a, s)));
        }
    }
};

fn wrapNotes(a: c.Alloc, notes: []const Str) ![]const Str {
    if (notes.len == 0) return &.{};
    var result: c.List(Str) = .empty;
    for (notes) |note| try result.appendSlice(a, try c.wrapLines(a, note, 36));
    return result.items;
}

/// A placement can replace line slices, never a declaration's members.
pub const Box = struct {
    element: c.Id = .none,
    id: Str,
    name: Str,
    kind: Str = "",
    scope: Str = "",
    group: usize = 0,
    frame: ?usize = null,
    groups: []const Group = &.{},
    inner: ?Grid = null,
    notes: []const Str = &.{},
    fields: []const Str = &.{},
    methods: []const Str = &.{},
    w: usize = 0,
    h: usize = 0,
    slots: usize = 0,
    component: usize = 0,

    pub fn measure(self: *Box) void {
        if (self.inner) |g| {
            self.w = @max(width(self.name) + 4, g.w + 2);
            self.h = g.h + 3;
            return;
        }
        self.w = @max(width(self.name), width(self.kind), width(self.scope)) + 4;
        self.h = 3 + @as(usize, @intFromBool(self.kind.len > 0)) + @as(usize, @intFromBool(self.scope.len > 0));
        for ([_][]const Str{ self.fields, self.methods, self.notes }) |section| {
            if (section.len > 0) self.h += 1 + section.len;
            for (section) |entry| self.w = @max(self.w, width(entry) + 4);
        }
    }
    fn foldFields(self: *Box, a: c.Alloc) !void {
        if (self.fields.len == 0) return;
        var col = width(self.name);
        for (self.fields) |field| {
            var words = std.mem.tokenizeScalar(u8, field, ' ');
            while (words.next()) |word| col = @max(col, width(word));
        }
        if (col + 4 >= self.w) return;
        var wrapped: c.List(Str) = .empty;
        for (self.fields) |field| try wrapped.appendSlice(a, try c.wrapLines(a, field, col));
        self.fields = wrapped.items;
        self.measure();
    }
    pub fn draw(self: Box, ctx: *Ctx, g: *Grid, x: usize, y: usize, w: usize, pad: struct {
        top: usize = 0,
        bottom: usize = 0,
        highlight_name: bool = false,
    }) void {
        const h = self.h + pad.top + pad.bottom;
        const prior = g.owner;
        g.owner = self.element;
        defer g.owner = prior;
        g.claim(x, y, w, h);
        g.frame(x, y, w, h, .rect);
        if (self.inner) |inner| {
            g.markFrame(ctx, self.id, x, y, w, h);
            const title_x = x + (w - width(self.name)) / 2;
            g.write(title_x, y + 1, self.name, .title);
            g.mark(ctx, self.id, title_x, y + 1, width(self.name), 1);
            g.blit(x + (w - inner.w) / 2, y + 2, inner);
            return;
        }
        g.mark(ctx, self.id, x, y, w, h);
        var row = y + 1 + pad.top;
        const right = x + w - 1;
        for ([_]Str{ self.scope, self.kind, self.name }, 0..) |name, part| {
            if (name.len == 0) continue;
            const start = x + (w - width(name)) / 2;
            g.write(start, row, name, if (pad.highlight_name and part == 2) .title else .text);
            if (part == 0 and !g.overflow and self.frame == null) {
                // A flattened path still identifies every enclosing group.
                var index = self.group;
                while (index != 0) {
                    const group = self.groups[index];
                    const end = start + width(group.path);
                    for (end - width(group.title)..end) |col| g.at(col, row).owners.second = group.element;
                    index = group.parent;
                }
            }
            row += 1;
        }
        for ([_][]const Str{ self.fields, self.methods, self.notes }) |section| {
            if (section.len == 0) continue;
            g.put(x, row, "├", .border);
            g.line(x + 1, right, row, "─", .border);
            g.put(right, row, "┤", .border);
            row += 1;
            for (section) |entry| {
                g.write(x + @as(usize, if (w < self.w) 1 else 2), row, entry, .text);
                row += 1;
            }
        }
    }
};
fn typeChar(ch: u8) bool {
    return ch >= 128 or std.ascii.isAlphanumeric(ch) or ch == '_';
}

// Tildes open a type parameter list between two type tokens. Adjacent
// closing tildes in Map~List~T~~ must close both lists, not start another.
fn genericOpens(s: Str, i: usize) bool {
    return i > 0 and i + 1 < s.len and (typeChar(s[i - 1]) or s[i - 1] == ']') and
        (typeChar(s[i + 1]) or s[i + 1] == '?');
}
fn generics(a: c.Alloc, s: Str) !Str {
    if (c.find(s, "~") == null) return s;
    const out = try a.dupe(u8, s);
    var depth: usize = 0;
    for (s, 0..) |ch, i| {
        if (ch != '~') continue;
        if (genericOpens(s, i)) {
            depth += 1;
            out[i] = '<';
        } else {
            if (depth == 0) return bad;
            depth -= 1;
            out[i] = '>';
        }
    }
    if (depth != 0) return bad;
    return out;
}
fn aliasStart(s: Str) ?usize {
    if (!c.ends(s, "]")) return null;
    var depth: usize = 0;
    for (s, 0..) |ch, i| {
        if (ch == '[' and depth == 0) return i;
        if (ch == '~') {
            if (genericOpens(s, i)) depth += 1 else depth -|= 1;
        }
    }
    return null;
}

// Braces delimit class bodies and namespaces even when several
// appear on one line. Braces inside display labels are part of the label.
fn classStatements(a: c.Alloc, lines: []const Str) ![]const Str {
    var parts: c.List(Str) = .empty;
    // Most inputs already have one statement per line. Borrow those
    // slices directly until an inline brace actually needs splitting.
    for (lines, 0..) |line, line_index| {
        if (parts.items.len == 0) {
            const brace = c.any(line, "{}") orelse continue;
            if (eq(line, "}") or (line[brace] == '{' and brace + 1 == line.len)) continue;
            try parts.appendSlice(a, lines[0..line_index]);
        }

        var start: usize = 0;
        var quoted: ?u8 = null;
        var brackets: usize = 0;
        for (line, 0..) |ch, i| {
            if (quoted) |q| {
                if (ch == q and !c.escaped(line, i)) quoted = null;
                continue;
            }
            if (ch == '"' or ch == '`') {
                quoted = ch;
                continue;
            }
            if (ch == '[') brackets += 1;
            if (ch == ']') brackets -|= 1;
            if (brackets != 0) continue;
            if (ch == '{') {
                try parts.append(a, trim(line[start .. i + 1]));
                start = i + 1;
            } else if (ch == '}') {
                const body = trim(line[start..i]);
                if (body.len > 0) try parts.append(a, body);
                try parts.append(a, line[i .. i + 1]);
                start = i + 1;
            }
        }
        const rest = trim(line[start..]);
        if (rest.len > 0) try parts.append(a, rest);
    }
    return if (parts.items.len == 0) lines else parts.items;
}
const Mark = enum {
    none,
    arrow,
    triangle,
    diamond,
    hollow,
    socket,
    pub fn glyph(m: Mark, hor: bool, back: bool) Str {
        return switch (m) {
            .none => "",
            .diamond => "◆",
            .hollow => "◇",
            .socket => "○",
            .triangle => if (hor) (if (back) @as(Str, "◁") else "▷") else if (back) "△" else "▽",
            .arrow => if (hor) (if (back) @as(Str, "◄") else "▶") else if (back) "▲" else "▼",
        };
    }
};
pub const Link = struct {
    element: c.Id = .none,
    ends: [2]usize,
    card: [2]Str = .{ "", "" },
    marks: [2]Mark = .{ .none, .none },
    dotted: bool = false,
    label: Str = "",

    source: Str = "",
    pub fn stroke(l: Link, hor: bool) Str {
        if (hor) return if (l.dotted) "╌" else "─";
        return if (l.dotted) "╎" else "│";
    }
    fn gap(l: Link, hor: bool) usize {
        const a = width(l.card[0]);
        const b = width(l.card[1]);
        const n = width(l.label);
        if (!hor) return if (a + b == 0) 2 else 3;
        return if (a + b == 0) @max(n + 3, 4) else n + a + b + 4 + @as(usize, @intFromBool(a > 0 and b > 0));
    }
    fn draw(l: Link, g: *Grid, hor: bool, rev: bool, base: usize, mid: usize) void {
        g.owner = l.element;
        const len = l.gap(hor);
        const end = base + len;
        const head = l.marks[1];
        const tail = l.marks[0];
        if (hor) {
            const x = if (rev) end else base - 1;
            if (tail != .none) g.put(x, mid, tail.glyph(true, !rev), .edge) else g.put(x, mid, if (rev) "┤" else "├", .border);
            g.line(base, end, mid, l.stroke(true), .edge);
            if (head != .none) g.put(if (rev) base else end - 1, mid, head.glyph(true, rev), .edge) else if (l.card[1].len != 0) g.put(if (rev) base - 1 else end, mid, if (rev) "├" else "┤", .border);
            const a = width(l.card[0]);
            const b = width(l.card[1]);
            const left = if (rev) l.card[1] else l.card[0];
            const right = if (rev) l.card[0] else l.card[1];
            g.write(base, mid - 1, left, .edgeLabel);
            g.write(end - width(right), mid - 1, right, .edgeLabel);
            const free = len - a - b;
            g.write(base + width(left) + (free - width(l.label)) / 2, mid - 1, l.label, .edgeLabel);
        } else {
            const y = if (rev) end else base - 1;
            if (tail != .none) g.put(mid, y, tail.glyph(false, !rev), .edge) else g.put(mid, y, if (rev) "┴" else "┬", .border);
            if (head == .none and l.card[1].len != 0) g.put(mid, if (rev) base - 1 else end, if (rev) "┬" else "┴", .border);
            for (0..len) |i| {
                const row = if (rev) end - 1 - i else base + i;
                g.put(mid, row, if (i == len - 1 and head != .none) head.glyph(false, rev) else l.stroke(false), .edge);
                g.write(mid + 1, row, if (i == 1) l.label else l.card[i / 2], .edgeLabel);
            }
        }
    }
};
fn cardinality(s: Str) !Str {
    if (c.oneOf(s, "|| 1") or c.ieq(s, "only one") or c.ieq(s, "exactly one")) return "1";
    if (c.oneOf(s, "|o o|") or c.ieq(s, "zero or one") or c.ieq(s, "one or zero")) return "0..1";
    if (c.oneOf(s, "}o o{ many(0) 0+ many") or c.ieq(s, "zero or more")) return "*";
    if (c.oneOf(s, "}| |{ many(1) 1+") or c.ieq(s, "one or more")) return "1..*";
    return bad;
}
const outside = c.outside;
fn entityToken(input: *Str) !Str {
    const raw = input.*;
    var quoted = false;
    var alias = false;
    for (raw, 0..) |ch, i| {
        if (ch == '"' and !c.escaped(raw, i)) quoted = !quoted;
        if (quoted) continue;
        if (ch == '[') alias = true;
        if (ch == ']') alias = false;
        if (alias) continue;
        const card = i > 0 and i + 6 <= raw.len and c.oneOf(raw[i + 2 .. i + 4], "-- ..") and c.any(raw[i .. i + 1], "|o}") != null;
        if (ch == ':' and ((i > 0 and raw[i - 1] == ':') or starts(raw[i..], ":::"))) continue;
        if (card or std.ascii.isWhitespace(ch) or ch == ':') {
            input.* = trim(raw[i..]);
            return raw[0..i];
        }
    }
    if (quoted or alias or raw.len == 0) return bad;
    input.* = "";
    return raw;
}
fn splitStyle(input: Str) ?[2]Str {
    const idx = outside(input, ":::") orelse return null;
    return .{ trim(input[0..idx]), trim(input[idx + 3 ..]) };
}

const Group = struct {
    element: c.Id = .none,
    id: Str,
    title: Str,
    path: Str,
    parent: usize,
    dir: Dir,
};
const Builder = struct {
    a: c.Alloc,
    limits: c.Limits,
    er: bool,
    nodes: c.List(Entity) = .empty,
    links: c.List(Link) = .empty,
    dir: Dir = .td,
    ctx: *c.Parser,
    scope: Str = "",
    group: usize = 0,
    groups: c.List(Group) = .empty,
    notes: c.List(c.Heading) = .empty,

    fn resolve(self: *Builder, input: Str) !usize {
        const style = if (self.er) splitStyle(input) else null;
        const s = if (style) |kv| kv[0] else input;
        const alias = if (self.er) aliasStart(s) else null;
        const raw = trim(s[0 .. alias orelse s.len]);
        const quoted = raw.len >= 2 and (if (self.er) raw[0] == '"' else raw[0] == '`') and raw[raw.len - 1] == raw[0];
        const full = if (quoted) raw[1 .. raw.len - 1] else raw;
        const base = if (!self.er and !quoted) c.find(full, "~") orelse full.len else full.len;
        const key = full[0..base];
        const generic = full[base..];
        const name = if (alias) |k| try c.label(self.a, s[k + 1 .. s.len - 1]) else if (self.er or quoted) try c.decode(self.a, full) else if (generic.len == 0) full else try generics(self.a, full);
        if (key.len == 0 or name.len == 0 or (!quoted and !c.id(key))) return bad;
        if (style) |kv| try self.ctx.classes(key, kv[1]);
        for (self.nodes.items, 0..) |*b, i| if (eq(b.id, key)) {
            try self.ctx.index.reference(b.element, input);
            if (generic.len > 0) {
                if (b.generic.len > 0 and !eq(generic, b.generic)) return bad;
                b.generic = generic;
                if (eq(b.name, key)) b.name = name;
            }
            if (alias != null) {
                if (!eq(b.name, key) and !eq(b.name, name)) return bad;
                b.name = name;
            }
            if (b.scope.len == 0 and self.scope.len > 0 and !b.declared) {
                b.scope = self.scope;
                b.group = self.group;
            }
            return i;
        };
        if (self.nodes.items.len >= self.limits.max_nodes) return error.LimitNodes;
        const element = for (self.groups.items) |group| {
            if (!self.er or !eq(key, group.id)) continue;
            try self.ctx.index.reference(group.element, input);
            break group.element;
        } else try self.ctx.index.add(.node, key, input);
        try self.nodes.append(self.a, .{ .element = element, .id = key, .name = name, .generic = generic, .scope = self.scope, .group = self.group });
        return self.nodes.items.len - 1;
    }
    fn relation(self: *Builder, s: Str) !Link {
        if (self.er) {
            var input = s;
            const left = try entityToken(&input);
            var cards: [2]Str = undefined;
            var dotted = false;
            if (input.len >= 6 and c.oneOf(input[2..4], "-- ..")) {
                cards = .{ try cardinality(input[0..2]), try cardinality(input[4..6]) };
                dotted = input[2] == '.';
                input = trim(input[6..]);
            } else {
                const pair = c.cut(input, " to ") orelse return bad;
                dotted = c.ends(pair[0], " optionally");
                cards[0] = try cardinality(if (dotted) trim(pair[0][0 .. pair[0].len - " optionally".len]) else pair[0]);
                for ([_]Str{ "zero or more", "one or more", "zero or one", "one or zero", "only one", "exactly one", "many(0)", "many(1)", "0+", "1+", "many", "1" }) |token| {
                    if (!starts(pair[1], token) or pair[1].len <= token.len or !std.ascii.isWhitespace(pair[1][token.len])) continue;
                    cards[1] = try cardinality(token);
                    input = trim(pair[1][token.len..]);
                    break;
                } else return bad;
            }
            const right = try entityToken(&input);
            const label = if (input.len == 0) "" else trim(input[1..]);
            if (input.len > 0 and (input[0] != ':' or label.len == 0)) return bad;
            return .{
                .ends = .{ try self.resolve(left), try self.resolve(right) },
                .card = cards,
                .dotted = dotted,
                .label = try c.label(self.a, label),
            };
        }
        const colon = outside(s, ":") orelse s.len;
        const raw = trim(s[0..colon]);
        const label = if (colon < s.len) trim(s[colon + 1 ..]) else "";
        // Match both ends together, from the longest operator to the shortest.
        const ops = [_]struct { Str, Mark, Mark }{
            .{ "<|--|>", .triangle, .triangle },
            .{ "<|..|>", .triangle, .triangle },
            .{ "<-->", .arrow, .arrow },
            .{ "<..>", .arrow, .arrow },
            .{ "<|--", .triangle, .none },
            .{ "--|>", .none, .triangle },
            .{ "<|..", .triangle, .none },
            .{ "..|>", .none, .triangle },
            .{ "<--", .arrow, .none },
            .{ "-->", .none, .arrow },
            .{ "<..", .arrow, .none },
            .{ "..>", .none, .arrow },
            .{ "*--", .diamond, .none },
            .{ "--*", .none, .diamond },
            .{ "o--", .hollow, .none },
            .{ "--o", .none, .hollow },
            .{ "()--", .socket, .none },
            .{ "--()", .none, .socket },
            .{ "--", .none, .none },
            .{ "..", .none, .none },
        };
        for (ops) |entry| {
            const op, const source, const target = entry;
            const i = outside(raw, op) orelse continue;
            if ((source == .hollow and i > 0 and !std.ascii.isWhitespace(raw[i - 1])) or
                (target == .hollow and i + op.len < raw.len and !std.ascii.isWhitespace(raw[i + op.len]))) continue;
            var left = trim(raw[0..i]);
            var right = trim(raw[i + op.len ..]);
            var l = Link{ .ends = undefined, .label = try c.decode(self.a, label), .dotted = c.find(op, "..") != null };
            if (c.find(left, "\"")) |q| {
                const part = trim(left[q..]);
                if (part.len < 2 or !c.ends(part, "\"") or c.find(c.unquote(part), "\"") != null) return bad;
                l.card[0] = try c.decode(self.a, c.unquote(part));
                left = trim(left[0..q]);
            }
            if (starts(right, "\"")) l.card[1] = try c.decode(self.a, try c.token(&right));
            l.ends = .{ try self.resolve(left), try self.resolve(right) };
            l.marks = .{ source, target };
            return l;
        }
        return bad;
    }
    fn read(self: *Builder, lines: []const Str) !void {
        const ctx = self.ctx;
        var open: ?usize = null;

        var depth: usize = 0;
        if (self.er) try self.groups.append(self.a, .{ .id = "", .title = "", .path = "", .parent = 0, .dir = self.dir });
        const statements = if (self.er) lines else try classStatements(self.a, lines);
        for (statements) |raw| {
            try ctx.locate(raw);
            var s = raw;
            if (open) |i| {
                if (c.ends(s, "}")) {
                    open = null;
                    s = trim(s[0 .. s.len - 1]);
                }
                if (s.len > 0) {
                    try ctx.index.reference(self.nodes.items[i].element, s);
                    try self.nodes.items[i].member(self.a, s, self.er, self.limits.max_box_members);
                }
                continue;
            }
            if (try ctx.directive(s, if (self.er) .er else .class)) continue;
            if (starts(s, "direction ")) {
                const dir = try Dir.parse(trim(s[10..]));
                if (depth == 0) self.dir = dir else if (!self.er) return bad;
                if (self.er) self.groups.items[self.group].dir = dir;
                continue;
            }
            const group = if (self.er) starts(s, "subgraph ") else (starts(s, "namespace ") and c.ends(s, "{"));
            if (group) {
                const raw_group = trim(if (self.er) s[9..] else s[10 .. s.len - 1]);
                const alias = aliasStart(raw_group);
                const id = c.unquote(trim(raw_group[0 .. alias orelse raw_group.len]));
                if (id.len == 0 or (!c.id(id) and !starts(raw_group, "\""))) return bad;
                const title = try c.label(self.a, if (alias) |k| raw_group[k + 1 .. raw_group.len - 1] else raw_group);
                if (title.len == 0) return bad;
                if (self.groups.items.len == 0) try self.groups.append(self.a, .{ .id = "", .title = "", .path = "", .parent = 0, .dir = self.dir });
                depth += 1;
                self.scope = if (self.scope.len == 0) title else try c.fmt(self.a, "{s} / {s}", .{ self.scope, title });
                if (self.groups.items.len - 1 >= ctx.limits.max_scopes) return error.LimitScopes;
                if (self.er) for (self.groups.items) |prev| {
                    if (eq(id, prev.id)) return bad;
                };
                const element = for (self.nodes.items) |node| {
                    if (!self.er or !eq(id, node.id)) continue;
                    try ctx.index.reference(node.element, raw_group);
                    ctx.index.entries.items[node.element.index()].kind = .group;
                    break node.element;
                } else try ctx.index.add(.group, id, raw_group);
                ctx.index.entries.items[element.index()].scope = self.groups.items[self.group].path;
                const child = Group{ .element = element, .id = id, .title = title, .path = self.scope, .parent = self.group, .dir = self.groups.items[self.group].dir };
                self.group = self.groups.items.len;
                try self.groups.append(self.a, child);
                continue;
            }
            if (depth != 0 and eq(s, if (self.er) "end" else "}")) {
                self.group = self.groups.items[self.group].parent;
                depth -= 1;
                self.scope = self.groups.items[self.group].path;
                continue;
            }
            if (!self.er) {
                if (starts(s, "note ")) {
                    var body = trim(s[5..]);
                    const target = if (starts(body, "for ")) blk: {
                        const key, const content = c.word(body[4..]);
                        body = content;
                        break :blk try self.resolve(key);
                    } else null;
                    if (!starts(body, "\"") or !c.ends(body, "\"") or body.len < 3) return bad;

                    const text = try c.label(self.a, body);
                    if (width(text) == 0) return bad;
                    if (target) |i| {
                        try ctx.index.reference(self.nodes.items[i].element, s);
                        try self.nodes.items[i].notes.append(self.a, text);
                    } else try self.notes.append(self.a, .{ .element = try ctx.index.add(.note, "", s), .text = text });
                    continue;
                }
                if (starts(s, "<<")) {
                    const end = (c.find(s, ">>") orelse return bad) + 2;
                    const i = try self.resolve(trim(s[end..]));
                    try ctx.index.reference(self.nodes.items[i].element, s);
                    try self.nodes.items[i].member(self.a, s[0..end], false, self.limits.max_box_members);
                    continue;
                }
                if (!starts(s, "class ")) {
                    if (outside(s, ":")) |j| {
                        const key = trim(s[0..j]);
                        if (c.any(key, " \t") == null and c.find(key, "--") == null and c.find(key, "..") == null) {
                            const i = try self.resolve(key);
                            try ctx.index.reference(self.nodes.items[i].element, s);
                            try self.nodes.items[i].member(self.a, trim(s[j + 1 ..]), false, self.limits.max_box_members);
                            continue;
                        }
                    }
                }
            }
            var tail = s;
            const entity_only = if (self.er) blk: {
                _ = try entityToken(&tail);
                break :blk tail.len == 0 or eq(tail, "{");
            } else false;
            if (entity_only or (!self.er and starts(s, "class "))) {
                if (!self.er) s = trim(s[6..]);
                const brace = outside(s, "{") orelse s.len;
                var decl = trim(s[0..brace]);
                const style = splitStyle(decl);
                if (style) |kv| decl = kv[0];
                const annotation = if (!self.er) outside(decl, " <<") else null;
                const kind = if (annotation) |k| trim(decl[k..]) else "";
                if (annotation) |k| decl = trim(decl[0..k]);
                const alias = if (self.er) null else aliasStart(decl);
                const i = try self.resolve(trim(decl[0 .. alias orelse decl.len]));
                const box = &self.nodes.items[i];
                if (box.declared and !(self.er and brace < s.len and box.fields.items.len == 0)) return bad;
                try ctx.index.reference(box.element, s);
                box.declared = true;
                if (self.scope.len != 0) {
                    box.scope = self.scope;
                    box.group = self.group;
                }
                if (kind.len != 0) try box.member(self.a, kind, false, self.limits.max_box_members);
                if (style) |kv| try ctx.classes(box.id, kv[1]);
                if (alias) |k| {
                    box.name = try generics(self.a, try c.label(self.a, decl[k + 1 .. decl.len - 1]));
                    if (box.name.len == 0) return bad;
                }
                if (brace < s.len) open = i;
            } else {
                if (self.links.items.len >= self.limits.max_edges) return error.LimitEdges;
                var rel = try self.relation(s);
                rel.source = s;
                rel.element = try ctx.index.edge(.relationship, s, .{
                    .ends = .{ self.nodes.items[rel.ends[0]].element, self.nodes.items[rel.ends[1]].element },
                    .marks = .{ @tagName(rel.marks[0]), @tagName(rel.marks[1]) },
                    .cards = rel.card,
                });
                ctx.index.entries.items[rel.element.index()].scope = self.scope;
                try self.links.append(self.a, rel);
            }
        }
        if (open != null or depth != 0 or self.nodes.items.len == 0) return bad;
        for (self.nodes.items) |*b| {
            if (self.er) for (self.groups.items, 0..) |group, k| {
                if (!eq(b.id, group.id)) continue;
                if (b.declared) return bad;
                b.frame = k;
                b.group = group.parent;
                b.name = group.path;
                b.scope = "«subgraph»";
            };
        }
    }
};

pub const Model = struct {
    entities: []const Entity,
    links: []const Link,
    groups: []const Group,
    framed: bool,
    notes: []const c.Heading,
    er: bool,
    dir: Dir,
};

pub fn parse(ctx: *c.Parser, lines: []const Str, er: bool) c.Err!Model {
    var builder = Builder{ .a = ctx.a, .limits = ctx.limits, .er = er, .ctx = ctx };
    try builder.read(lines);
    const entities = builder.nodes.items;
    for (entities) |entity| {
        if (entity.frame == null) ctx.index.entries.items[entity.element.index()].scope = entity.scope;
    }
    const groups = builder.groups.items;
    var framed = er and groups.len > 1;
    if (framed) for (groups[1..], 1..) |group, i| {
        for (entities) |entity| {
            if (entity.group == i) break;
        } else {
            for (groups[i + 1 ..]) |child| {
                if (child.parent == i) break;
            } else {
                ctx.location = ctx.index.range(group.id);
                return bad;
            }
        }
    };
    // Links between members of different groups need one shared routing plane.
    if (framed) for (builder.links.items) |rel| {
        if (entities[rel.ends[0]].group == entities[rel.ends[1]].group) continue;
        try ctx.warnAt(rel.source, .grouped_link, "cross-group ER link: group paths shown in headings instead of frames");
        framed = false;
        break;
    };
    return .{ .entities = entities, .links = builder.links.items, .groups = groups, .framed = framed, .notes = builder.notes.items, .er = er, .dir = builder.dir };
}

const Panel = struct {
    nodes: []Box,
    links: []const Link,
    notes: []const Str = &.{},
    er: bool,
    dir: Dir,
};

pub fn layout(ctx: *Ctx, model: Model) c.Err!Grid {
    const boxes = try ctx.a.alloc(Box, model.entities.len);
    for (boxes, model.entities) |*box, entity| {
        box.* = .{
            .element = entity.element,
            .id = entity.id,
            .name = entity.name,
            .kind = entity.kind,
            .scope = entity.scope,
            .group = entity.group,
            .groups = model.groups,
            .frame = entity.frame,
            .fields = entity.fields.items,
            .methods = entity.methods.items,
            .notes = try wrapNotes(ctx.a, entity.notes.items),
        };
        box.measure();
    }
    var note_rows: c.List(Str) = .empty;
    var note_ids: c.List(c.Id) = .empty;
    for (model.notes) |note| {
        const rows = try c.wrapLines(ctx.a, note.text, 36);
        try note_rows.appendSlice(ctx.a, rows);
        try note_ids.appendNTimes(ctx.a, note.element, rows.len);
    }
    const notes = note_rows.items;
    const panel = Panel{ .nodes = boxes, .links = model.links, .dir = model.dir, .er = model.er, .notes = notes };
    if (model.framed) return grouped(ctx, panel, model.groups) catch |err| {
        if (err != error.TooWide) return err;
        try ctx.work.candidate();
        for (boxes) |*box| try box.foldFields(ctx.a);
        return grouped(ctx, panel, model.groups);
    };
    const result = try pack(ctx, panel);
    if (notes.len == 0) return result;
    const size = c.measureLines(notes);
    var page = try Grid.init(ctx, @max(size[0], result.w), size[1] + result.h);
    for (notes, note_ids.items, 0..) |note, element, y| {
        page.owner = element;
        page.write(0, y, note, .edgeLabel);
    }
    page.blit(0, size[1], result);
    return page;
}

// Render closed ER groups from the leaves up. Relations between groups
// terminate on the frames, not an unrelated member.
fn grouped(ctx: *Ctx, model: Panel, groups: []const Group) !Grid {
    const nodes = model.nodes;
    const panels = try ctx.a.alloc(Grid, groups.len);
    const index = try ctx.a.alloc(usize, nodes.len);
    const referenced = try ctx.a.alloc(bool, groups.len);
    @memset(referenced, false);
    var k = groups.len;
    while (k > 0) {
        k -= 1;
        var local_nodes: c.List(Box) = .empty;
        var local_links: c.List(Link) = .empty;
        for (nodes, 0..) |original, i| {
            if (original.group != k) continue;
            var box = original;
            box.scope = "";
            if (box.frame) |j| {
                referenced[j] = true;
                box.name = groups[j].title;
                box.inner = panels[j];
            }
            index[i] = local_nodes.items.len;
            try local_nodes.append(ctx.a, box);
        }
        for (groups[k + 1 ..], k + 1..) |group, j| {
            if (group.parent != k or referenced[j]) continue;
            try local_nodes.append(ctx.a, .{ .element = group.element, .id = group.id, .name = group.title, .inner = panels[j] });
        }
        if (local_nodes.items.len == 0) return c.layout;
        for (local_nodes.items) |*box| box.measure();
        for (model.links) |rel| {
            if (nodes[rel.ends[0]].group != k) continue;
            var link = rel;
            link.ends = .{ index[rel.ends[0]], index[rel.ends[1]] };
            try local_links.append(ctx.a, link);
        }
        if (k != 0) try ctx.work.candidate();
        panels[k] = try pack(ctx, .{ .nodes = local_nodes.items, .links = local_links.items, .er = true, .dir = groups[k].dir });
    }
    return panels[0];
}

fn pack(ctx: *Ctx, model: Panel) c.Err!Grid {
    return arrange(ctx, model) catch |err| {
        if (err != error.TooWide or !model.er) return err;
        try ctx.work.candidate();
        for (model.nodes) |*node| try node.foldFields(ctx.a);
        return arrange(ctx, model);
    };
}

fn arrange(ctx: *Ctx, model: Panel) c.Err!Grid {
    const er = model.er;
    const nodes = model.nodes;
    const links = model.links;
    const hor = model.dir == .lr or model.dir == .rl;
    const rev = model.dir == .rl or model.dir == .bt;
    var maxw: usize = 0;
    var maxh: usize = 0;
    var sumw: usize = 0;
    var sumh: usize = 0;
    for (nodes, 0..) |*b, i| {
        b.component = i;
        maxw = @max(maxw, b.w);
        maxh = @max(maxh, b.h);
        sumw += b.w;
        sumh += b.h;
    }
    if (links.len == 0 and (nodes.len > 1 or er or hor)) {
        var placement = try @import("panels.zig").arrange(ctx, nodes, .{
            .vertical = hor,
            .center = er,
            .header = c.measureLines(model.notes),
        });
        for (nodes, placement.origins) |b, pt| {
            b.draw(ctx, &placement.grid, pt.x, pt.y, b.w, .{});
        }
        return placement.grid;
    }
    if (!er and nodes.len >= 3 and links.len >= 2) {
        if (try @import("class_layout.zig").render(ctx, nodes, links, hor, rev, c.measureLines(model.notes))) |g| return g;
    }
    const order = try ctx.a.alloc(usize, nodes.len);
    if (!try paths.topoChain(ctx.a, links, order)) {
        // A disconnected cycle can leave a partial chain in the output slice.
        for (order, 0..) |*k, i| k.* = i;
        return routed(ctx, model, order, hor, rev, maxw, maxh);
    }
    if (rev) std.mem.reverse(usize, order);
    const mid = if (hor) maxh / 2 else (maxw + 1) / 2;
    var w = if (hor) sumw else mid * 2;
    var h = if (hor) maxh else sumh;
    for (links) |l| {
        if (hor) w += l.gap(true) else {
            h += l.gap(false);
            w = @max(w, mid + 1 + @max(width(l.label), width(l.card[0]), width(l.card[1])));
        }
    }
    var g = try Grid.init(ctx, w, h);
    var pos: usize = 0;
    const origins = try ctx.a.alloc(usize, nodes.len);
    for (order, 0..) |i, j| {
        const box = nodes[i];
        origins[i] = pos;
        box.draw(ctx, &g, if (hor) pos else mid - box.w / 2, if (hor) mid - box.h / 2 else pos, box.w, .{});
        pos += if (hor) box.w else box.h;
        if (j + 1 < order.len) {
            for (links) |l| if (l.ends[@intFromBool(rev)] == i) {
                pos += l.gap(hor);
                break;
            };
        }
    }
    for (links) |l| {
        const i = l.ends[@intFromBool(rev)];
        l.draw(&g, hor, rev, origins[i] + if (hor) nodes[i].w else nodes[i].h, mid);
    }
    return g;
}

fn component(nodes: []Box, i: usize, j: usize) bool {
    return nodes[i].component < nodes[j].component;
}

// On a single bank of rails, two relationships with distinct endpoints
// must cross exactly when their endpoints alternate along the bank.
const RailPort = struct {
    edge: usize,
    end: usize,
    other: usize,

    const Order = struct {
        positions: []const usize,
        here: usize,

        fn less(o: Order, a: RailPort, b: RailPort) bool {
            const x = o.positions[a.other];
            const y = o.positions[b.other];
            // Close earlier arcs, draw loops, then open later arcs. Close
            // the innermost first and open the outermost first.
            if (x != y) {
                if (x < o.here and y < o.here or x > o.here and y > o.here) return x > y;
                return x < y;
            }
            // Parallel arcs visit the two boxes in opposite port orders.
            return if (x < o.here) a.edge > b.edge else a.edge < b.edge;
        }
    };
};

fn nestRails(a: c.Alloc, order: []usize, bank: []c.List(RailPort)) !void {
    const positions = try a.alloc(usize, order.len);
    for (order, 0..) |v, i| positions[v] = i;
    // Swapping neighbors only affects pairs with one end on each box.
    // Compare their other ends in cyclic order starting after the pair.
    for ([_]bool{ false, true }) |reverse| {
        for (1..order.len) |j| {
            const i = if (reverse) order.len - j else j;
            const left = order[i - 1];
            const right = order[i];
            var before: usize = 0;
            var after: usize = 0;
            for (bank[left].items) |p| {
                if (p.other == left or p.other == right) continue;
                const x = positions[p.other];
                for (bank[right].items) |q| {
                    if (q.other == right or q.other == left or p.other == q.other) continue;
                    const y = positions[q.other];
                    const crosses = if ((x < i) == (y < i)) x < y else x > y;
                    if (crosses) before += 1 else after += 1;
                }
            }
            if (after < before) {
                std.mem.swap(usize, &order[i - 1], &order[i]);
                std.mem.swap(usize, &positions[left], &positions[right]);
            }
        }
    }
    for (order, 0..) |v, i| {
        const key = RailPort.Order{ .positions = positions, .here = i };
        std.mem.sort(RailPort, bank[v].items, key, RailPort.Order.less);
    }
}

const Rail = struct {
    edge: usize,
    ports: [2]usize = undefined,
    slot: usize = 0,
    caption: ?usize = null,

    fn lo(r: Rail) usize {
        return @min(r.ports[0], r.ports[1]);
    }
    fn hi(r: Rail) usize {
        return @max(r.ports[0], r.ports[1]);
    }
    fn shorter(_: void, p: Rail, q: Rail) bool {
        return p.hi() - p.lo() < q.hi() - q.lo();
    }

    // Only stubs reaching farther rails can interrupt the caption.
    fn captionSlot(r: Rail, outer: []const Rail, tw: usize) ?usize {
        const len = r.hi() - r.lo() - 1;
        if (len < tw + paths.embed_padding) return null;
        const x = r.lo() + 1 + (len - tw - 2) / 2;
        for (outer) |other| for (other.ports) |p| {
            if (p >= x and p < x + tw + 2) return null;
        };
        return x;
    }
};

fn routed(ctx: *Ctx, model: Panel, order: []usize, hor: bool, rev: bool, maxw: usize, maxh: usize) !Grid {
    const nodes = model.nodes;
    const links = model.links;
    const rails = try ctx.a.alloc(Rail, links.len);
    const bank = try ctx.a.alloc(c.List(RailPort), nodes.len);
    @memset(bank, .empty);
    var gutter: usize = 0;
    for (links, 0..) |l, li| {
        rails[li] = .{ .edge = li };
        if (!hor) {
            const a = width(l.card[0]);
            const text = width(l.label);
            gutter = @max(gutter, width(l.card[1]), a + text + @as(usize, if (a > 0 and text > 0) 2 else 0));
        }
        for (l.ends, 0..) |i, k| {
            try bank[i].append(ctx.a, .{ .edge = li, .end = k, .other = l.ends[1 - k] });
        }
        if (model.er) {
            const n = nodes[l.ends[0]].component;
            const m = nodes[l.ends[1]].component;
            for (nodes) |*box| if (box.component == @max(n, m)) {
                box.component = @min(n, m);
            };
        }
    }
    if (model.er) {
        std.mem.sort(usize, order, nodes, component);
    } else {
        try nestRails(ctx.a, order, bank);
        if (rev) for (bank) |group| std.mem.reverse(RailPort, group.items);
    }
    if (rev) std.mem.reverse(usize, order);
    var used: usize = 0;
    for (order, 0..) |i, j| {
        const b = &nodes[i];
        if (j > 0) used += if (hor or (model.er and b.component != nodes[order[j - 1]].component)) @as(usize, 2) else 1;
        var slot = used + 1;
        for (bank[i].items) |port| {
            rails[port.edge].ports[port.end] = slot;
            slot += 2;
            if (hor) slot += width(links[port.edge].card[port.end]);
        }
        b.slots = if (hor) @max(b.w, slot - used + @intFromBool(model.er)) else @max(b.h, slot - used);
        used += b.slots;
    }
    // A containing arc always needs the farther rail. Disjoint vertical
    // arcs can share a column without adding a crossing or sharing a cell.
    if (!model.er) std.mem.sort(Rail, rails, {}, Rail.shorter);
    var depth: usize = 0;
    for (rails, 0..) |*r, j| {
        if (hor or model.er) {
            r.slot = j;
        } else {
            for (rails[0..j]) |inner| {
                if (inner.hi() < r.lo() or r.hi() < inner.lo()) continue;
                r.slot = @max(r.slot, inner.slot + 1);
            }
        }
        depth = @max(depth, r.slot + 1);
        if (hor) {
            const tw = width(links[r.edge].label);
            if (tw == 0) continue;
            if (!model.er) r.caption = r.captionSlot(rails[j + 1 ..], tw);
            if (r.caption == null) gutter = @max(gutter, tw);
        }
    }

    const rail = if (hor) maxh + 1 else maxw + gutter + 2;
    const stride: usize = if (model.er and !hor) 2 else 1;
    var g = if (hor) try Grid.init(ctx, used + gutter + @as(usize, @intFromBool(gutter > 0)), rail + depth) else try Grid.init(ctx, rail + (depth - 1) * stride + 1, used);
    var pos: usize = 0;
    for (order, 0..) |i, j| {
        const b = nodes[i];
        if (j > 0) pos += if (hor or (model.er and b.component != nodes[order[j - 1]].component)) @as(usize, 2) else 1;
        b.draw(ctx, &g, if (hor) pos else 0, if (hor) maxh - b.h else pos, if (hor) b.slots else maxw, .{ .bottom = if (hor) 0 else b.slots - b.h });
        pos += b.slots;
    }
    for (rails) |r| {
        const l = links[r.edge];
        g.owner = l.element;
        const track = rail + r.slot * stride;
        for (r.ports, 0..) |p, k| {
            const gate = if (hor) g.at(p, maxh - 1) else g.at(maxw - 1, p);
            if (l.ends[0] == l.ends[1] and k == 0) gate.path_origin = true;
            const card = l.card[k];
            const mark = if (l.marks[k] == .none) l.stroke(!hor) else l.marks[k].glyph(!hor, true);
            if (hor) {
                g.put(p, maxh - 1, "┬", .border);
                g.write(p + 1, maxh, card, .edgeLabel);
                g.put(p, maxh, mark, .edge);
                for (maxh + 1..track) |j| g.put(p, j, l.stroke(false), .edge);
                g.put(p, track, if (p == r.lo()) "└" else "┘", .edge);
            } else {
                g.put(maxw - 1, p, if (gate.stroke == .west) "┼" else "├", .border);
                g.write(maxw + 1, p - 1, card, .edgeLabel);
                if (k == 0) g.write(maxw + 1 + if (card.len == 0) @as(usize, 0) else width(card) + 2, p - 1, l.label, .edgeLabel);
                g.put(maxw, p, mark, .edge);
                g.line(maxw + 1, track, p, l.stroke(true), .edge);
                g.put(track, p, if (p == r.lo()) "┐" else "┘", .edge);
            }
        }
    }
    for (rails) |r| {
        const link = links[r.edge];
        g.owner = link.element;
        const track = rail + r.slot * stride;
        paths.rail(&g, hor, track, r.ports, link.stroke(hor));
        if (r.caption) |x| {
            if (!paths.embed(&g, x, track, link.label, width(link.label), null)) return c.layout;
        } else if (hor) g.write(used + 1, track, link.label, .edgeLabel);
    }
    return g;
}
