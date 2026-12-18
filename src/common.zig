const std = @import("std");
const uni = @import("width.zig");
pub const source_map = @import("source.zig");
pub const Id = source_map.Id;
pub const width = uni.width;
pub const Str = []const u8;
pub const Alloc = std.mem.Allocator;
pub const List = std.ArrayList;
pub const fmt = std.fmt.allocPrint;
pub const bad = error.UnsupportedSyntax;
pub const limit = error.ResourceLimit;
pub const layout = error.LayoutUnsupported;
pub const Err = error{ LimitNodes, LimitEdges, LimitScopes, LimitParticipants, LimitSequenceItems, LimitActivations, LimitPieSlices, LimitClassDefs, LimitTimelineRows, LimitMindmapNodes, LimitMindmapDepth, LimitGitBranches, LimitGitCommits, LimitBoxMembers, LimitGanttTasks, LimitXyPoints, FlowDepth, StateDepth, StateRegions, Series, UnsupportedSyntax, UnsupportedWidth, TooWide, ResourceLimit, LayoutUnsupported, OutOfMemory };
pub fn eq(s: Str, t: Str) bool {
    return std.mem.eql(u8, s, t);
}
pub fn ieq(s: Str, t: Str) bool {
    return std.ascii.eqlIgnoreCase(s, t);
}
pub fn starts(s: Str, t: Str) bool {
    return std.mem.startsWith(u8, s, t);
}
pub fn ends(s: Str, t: Str) bool {
    return std.mem.endsWith(u8, s, t);
}
pub fn trim(s: Str) Str {
    return std.mem.trim(u8, s, " \t\r\n");
}
pub fn find(s: Str, t: Str) ?usize {
    return std.mem.find(u8, s, t);
}
pub fn any(s: Str, t: Str) ?usize {
    return std.mem.findAny(u8, s, t);
}
pub fn cut(s: Str, sep: Str) ?[2]Str {
    const i = find(s, sep) orelse return null;
    return .{ trim(s[0..i]), trim(s[i + sep.len ..]) };
}
pub fn word(s: Str) [2]Str {
    const t = trim(s);
    const n = any(t, " \t\r\n") orelse t.len;
    return .{ t[0..n], trim(t[n..]) };
}
pub fn unquote(s: Str) Str {
    if (s.len >= 2 and (s[0] == '"' or s[0] == '\'') and s[0] == s[s.len - 1]) return s[1 .. s.len - 1];
    return s;
}
pub fn oneOf(s: Str, opts: Str) bool {
    var it = std.mem.tokenizeScalar(u8, opts, ' ');
    while (it.next()) |item| if (ieq(s, item)) return true;
    return false;
}
pub fn id(s: Str) bool {
    if (s.len == 0) return false;
    for (s) |b| if (b < 128 and !std.ascii.isAlphanumeric(b) and b != '_' and b != '-' and b != '.') return false;
    return width(s) > 0;
}
pub fn escaped(s: Str, i: usize) bool {
    var start = i;
    while (start > 0 and s[start - 1] == '\\') start -= 1;
    return (i - start) % 2 != 0;
}
pub fn outside(s: Str, sep: Str) ?usize {
    var q: ?u8 = null;
    for (s, 0..) |b, i| {
        if (q) |quote| {
            if (b == quote and !escaped(s, i)) q = null;
        } else if (b == '"' or b == '`') {
            q = b;
        } else if (starts(s[i..], sep)) return i;
    }
    return null;
}
pub fn token(s: *Str) !Str {
    const t = trim(s.*);
    if (t.len == 0) return bad;
    if (t[0] == '"') {
        const n = for (t[1..], 1..) |b, i| {
            if (b == '"' and !escaped(t, i)) break i;
        } else return bad;
        s.* = trim(t[n + 1 ..]);
        return t[1..n];
    }
    const v = word(t);
    s.* = v[1];
    return v[0];
}
pub fn entity(body: Str) ?u21 {
    if (eq(body, "#infin")) return '∞';
    if (eq(body, "nbsp")) return ' ';
    for ([_]Str{ "amp", "lt", "gt", "quot", "apos" }, "&<>\"'") |name, val| if (eq(body, name)) return val;
    if (!starts(body, "#")) return null;
    const hex = body.len > 1 and (body[1] == 'x' or body[1] == 'X');
    const n = std.fmt.parseInt(u21, body[if (hex) @as(usize, 2) else 1..], if (hex) 16 else 10) catch return null;
    return if (std.unicode.utf8ValidCodepoint(n) and n >= 32 and !(n >= 127 and n <= 159)) n else null;
}
pub fn label(a: Alloc, input: Str) Err!Str {
    const raw = trim(unquote(trim(input)));
    const md = raw.len >= 2 and raw[0] == '\x60' and raw[raw.len - 1] == '\x60';
    return normalize(a, raw, md, true);
}
pub fn decode(a: Alloc, s: Str) Err!Str {
    return normalize(a, s, false, false);
}
fn normalize(a: Alloc, s: Str, md: bool, tags: bool) Err!Str {
    if (any(s, "&#<\x60\t\r") == null and !(tags and find(s, "\\\"") != null)) return s;
    var out: List(u8) = .empty;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const b = s[i];
        if (tags and b == '\\' and starts(s[i..], "\\\"")) {
            try out.append(a, '"');
            i += 1;
            continue;
        }
        if (tags and b == '<') {
            if (find(s[i..], ">")) |n| {
                const tag = std.mem.trim(u8, s[i + 1 .. i + n], "/ ");
                const name = tag[0 .. any(tag, " /") orelse tag.len];
                if (oneOf(name, "br b strong i em u s strike del ins mark small big sub sup code kbd samp var tt span font q abbr cite pre")) {
                    if (ieq(name, "br")) try out.append(a, ' ');
                    i += n;
                    continue;
                }
            }
        }
        if (b == '&' or b == '#') {
            if (find(s[i..@min(i + 12, s.len)], ";")) |n| {
                const start = if (b == '&') i + 1 else i;
                if (entity(s[start .. i + n])) |cp| {
                    if (uni.forbidden(cp)) return error.UnsupportedWidth;
                    var buf: [4]u8 = undefined;
                    const len = std.unicode.utf8Encode(cp, &buf) catch return bad;
                    try out.appendSlice(a, buf[0..len]);
                    i += n;
                    continue;
                }
            }
        }
        if (md and (b == '\x60' or ((b == '*' or b == '_') and !(i > 0 and i + 1 < s.len and std.ascii.isAlphanumeric(s[i - 1]) and std.ascii.isAlphanumeric(s[i + 1]))))) continue;
        if (b == '\t' or b == '\r') return error.UnsupportedWidth;
        try out.append(a, b);
    }
    return out.items;
}
pub const Limits = extern struct {
    /// Live backing allocations per stage, including retained objects and scratch.
    max_bytes: usize = 64 * 1024 * 1024,
    max_candidates: usize = 4096,
    /// Sum of UTF-8 row lengths, without separators or host serialization.
    max_output_bytes: usize = 16 * 1024 * 1024,
    max_input_bytes: usize = 4096,
    max_cells: usize = 65536,
    max_nodes: usize = 96,
    max_edges: usize = 192,
    max_scopes: usize = 48,
    max_participants: usize = 32,
    max_sequence_items: usize = 128,
    max_activations: usize = 128,
    max_pie_slices: usize = 24,
    max_class_defs: usize = 64,
    max_timeline_rows: usize = 192,
    max_mindmap_nodes: usize = 256,
    max_mindmap_depth: usize = 32,
    max_git_branches: usize = 32,
    max_git_commits: usize = 192,
    max_box_members: usize = 64,
    max_gantt_tasks: usize = 64,
    max_xy_points: usize = 64,
    /// Total queue removals across all routing attempts in one render.
    max_search_steps: usize = 12_000_000,
};

pub const Shape = enum { rect, round, diamond };
pub const Role = enum { none, border, text, edge, edgeLabel, title };

pub const Style = struct { id: Str, classes: List(Str) = .empty, href: ?Str = null, hidden: bool = false };
fn cssName(s: Str) bool {
    if (!id(s) or eq(s, "__proto__") or eq(s, "prototype") or eq(s, "constructor")) return false;
    for (s) |b| if (b >= 128 or b == '.') return false;
    return true;
}
fn idList(s: Str) bool {
    if (s.len == 0) return false;
    var it = std.mem.splitScalar(u8, s, ',');
    while (it.next()) |raw| if (!id(trim(raw))) return false;
    return true;
}
fn cssNameList(s: Str) bool {
    if (s.len == 0) return false;
    var it = std.mem.splitScalar(u8, s, ',');
    while (it.next()) |raw| if (!cssName(trim(raw))) return false;
    return true;
}
fn isClassDirective(rest: Str) bool {
    var boundary = rest.len;
    while (boundary > 0 and !std.ascii.isWhitespace(rest[boundary - 1])) boundary -= 1;
    if (boundary == 0) return false;
    return idList(unquote(trim(rest[0..boundary]))) and cssNameList(trim(rest[boundary..]));
}
pub fn safeUrl(s: Str) bool {
    if (s.len == 0 or starts(s, "//") or any(s, " <>\"\\\t\r\n") != null) return false;
    var it = std.unicode.Utf8View.initUnchecked(s).iterator();
    while (it.nextCodepoint()) |cp| switch (cp) {
        0xa0, 0x1680, 0x2000...0x200a, 0x202f, 0x205f, 0x3000 => return false,
        else => {},
    };
    if (starts(s, "/") or starts(s, "#")) return true;
    const n: usize = if (starts(s, "https://")) 8 else if (starts(s, "http://")) 7 else return false;
    return n < s.len and any(s[n .. n + 1], "/?#") == null;
}
pub const Defs = struct {
    const Entry = struct { name: Str, props: List([2]Str) = .empty };
    entries: List(Entry) = .empty,
    fn validateProps(raw: Str) !void {
        if (raw.len == 0) return bad;
        var it = std.mem.splitScalar(u8, raw, ',');
        while (it.next()) |item| {
            const kv = cut(item, ":") orelse return bad;
            if (!cssName(kv[0]) or kv[1].len == 0 or any(kv[1], "\t\r") != null) return bad;
        }
    }
    fn define(self: *Defs, a: Alloc, names: Str, raw: Str, max_defs: usize) !void {
        try validateProps(raw);
        var tokens = std.mem.splitScalar(u8, names, ',');
        while (tokens.next()) |raw_name| {
            const name = trim(raw_name);
            if (!cssName(name)) return bad;
            const entry = for (self.entries.items) |*v| {
                if (eq(v.name, name)) break v;
            } else blk: {
                if (self.entries.items.len >= max_defs) return error.LimitClassDefs;
                try self.entries.append(a, .{ .name = name });
                break :blk &self.entries.items[self.entries.items.len - 1];
            };
            var it = std.mem.splitScalar(u8, raw, ',');
            props: while (it.next()) |item| {
                const kv = cut(item, ":") orelse return bad;
                for (entry.props.items) |*old| if (eq(old[0], kv[0])) {
                    old[1] = kv[1];
                    continue :props;
                };
                try entry.props.append(a, kv);
            }
        }
    }
};
pub const Heading = struct {
    element: Id = .none,
    text: Str = "",

    pub fn set(self: *Heading, parser: *Parser, raw: Str) !void {
        self.text = try label(parser.a, raw);
        if (width(self.text) == 0) return bad;
        if (self.element == .none) {
            self.element = try parser.index.add(.heading, "title", raw);
        } else try parser.index.reference(self.element, raw);
    }
};

pub const Notice = struct {
    pub const Kind = enum { collapsed, invisible_style, static_animation, unsupported_animation, omitted_icon, grouped_link };
    kind: Kind,
    range: ?source_map.Range,
    message: Str,
};

/// Only the parser can add definitions, resolve selectors or issue source warnings.
pub const Parser = struct {
    a: Alloc,
    limits: Limits,
    index: source_map.Builder,
    defs: Defs = .{},
    styles: List(Style) = .empty,
    inline_styles: usize = 0,
    main_branch: Str = "main",
    access_title: Str = "",
    access_description: Str = "",
    notices: List(Notice) = .empty,
    problem: enum { statement, endpoint, unsafe_link, unsupported, unresolved } = .statement,
    location: ?source_map.Range = null,
    cancel: ?*const std.atomic.Value(bool) = null,
    heading_ids: [3]Id = @splat(.none),
    edge_count: usize = 0,
    selectors: List(Str) = .empty,
    link_rules: List(struct { indices: Str, class: Str }) = .empty,

    pub fn init(a: Alloc, source: Str, limits: Limits) Parser {
        return .{ .a = a, .index = .{ .a = a, .source = source }, .limits = limits };
    }

    pub fn check(self: *const Parser) Err!void {
        if (self.cancel) |flag| if (flag.load(.monotonic)) return limit;
    }

    pub fn locate(self: *Parser, token_text: Str) Err!void {
        try self.check();
        self.location = self.index.range(token_text);
    }

    pub fn unresolved(self: *Parser, token_text: Str) Err {
        self.problem = .unresolved;
        self.location = self.index.range(token_text);
        return bad;
    }

    pub fn missingEndpoint(self: *Parser, statement: Str) void {
        self.problem = .endpoint;
        if (self.index.range(statement)) |span| {
            self.location = .{ .start = span.end, .end = span.end };
        }
    }

    pub fn accessHeading(self: *Parser, s: Str) !void {
        const value = try decode(self.a, trim(s[9..]));
        if (value.len == 0) return bad;
        const title = starts(s, "accTitle:");
        if (title) self.access_title = value else self.access_description = value;
        const element = &self.heading_ids[if (title) 1 else 2];
        if (element.* == .none) {
            element.* = try self.index.add(.heading, if (title) "accTitle" else "accDescr", s);
        } else try self.index.reference(element.*, s);
    }

    pub fn warnAt(self: *Parser, token_text: Str, kind: Notice.Kind, message: Str) !void {
        const origin = self.index.range(token_text);
        for (self.notices.items) |old| if (old.kind == kind and std.meta.eql(origin, old.range) and eq(old.message, message)) return;
        try self.notices.append(self.a, .{ .kind = kind, .range = origin, .message = message });
    }

    pub fn checkLink(self: *Parser, url: Str) !void {
        if (!safeUrl(url)) {
            self.problem = .unsafe_link;
            if (self.index.range(url)) |r| self.location = r;
            return bad;
        }
    }

    fn inlineClass(self: *Parser, properties: Str) !Str {
        while (true) {
            const name = try fmt(self.a, "style{d}", .{self.inline_styles});
            self.inline_styles += 1;
            // A later declaration or reference may reserve this name too.
            if (find(self.index.source, name) != null) continue;
            try self.defs.define(self.a, name, properties, self.limits.max_class_defs);
            return name;
        }
    }

    /// Link indices refer to expanded edges in source order, before graph sorting.
    pub fn linkStyles(self: *Parser) ![]List(Str) {
        const styles = try self.a.alloc(List(Str), self.edge_count);
        @memset(styles, .empty);

        // Entries still follow expansion order. A selector refers to the
        // original edge, even if a later collapse aggregates its geometry.
        const ids = try self.a.alloc(Id, self.edge_count);
        var count: usize = 0;
        for (self.index.entries.items) |entry| if (entry.kind == .relationship) {
            ids[count] = entry.id;
            count += 1;
        };
        std.debug.assert(count == ids.len);
        for (self.link_rules.items) |rule| {
            if (ieq(rule.indices, "default")) {
                for (styles, ids) |*slot, element| {
                    try self.index.reference(element, rule.indices);
                    try self.addLinkClass(slot, rule.class);
                }
            } else {
                var it = std.mem.splitScalar(u8, rule.indices, ',');
                while (it.next()) |tok| {
                    const idx = std.fmt.parseInt(usize, trim(tok), 10) catch return bad;
                    if (idx >= styles.len) return self.unresolved(trim(tok));
                    try self.index.reference(ids[idx], trim(tok));
                    try self.addLinkClass(&styles[idx], rule.class);
                }
            }
        }
        return styles;
    }

    fn addLinkClass(self: *Parser, names: *List(Str), name: Str) !void {
        for (names.items) |old| if (eq(old, name)) return;
        try names.append(self.a, name);
    }

    // Allocate one style index per selected edge, even when it has both a
    // name and a linkStyle rule. Only the emitted spans can mark it matched.
    pub fn bindEdge(self: *Parser, key: Str, indexed: List(Str)) !?u32 {
        if (key.len != 0) {
            for (self.styles.items, 0..) |*st, i| {
                if (!eq(st.id, key)) continue;
                try st.classes.appendSlice(self.a, indexed.items);
                return @intCast(i);
            }
        }
        if (indexed.items.len == 0) return null;
        const index = self.styles.items.len;
        try self.styles.append(self.a, .{ .id = "", .classes = indexed });
        return @intCast(index);
    }

    pub fn style(self: *Parser, key: Str) !*Style {
        if (!id(key)) return bad;
        for (self.styles.items) |*s| if (eq(s.id, key)) return s;
        try self.styles.append(self.a, .{ .id = key });
        return &self.styles.items[self.styles.items.len - 1];
    }
    pub fn classes(self: *Parser, key: Str, list: Str) !void {
        const st = try self.style(key);
        var it = std.mem.splitScalar(u8, list, ',');
        outer: while (it.next()) |name| {
            if (!cssName(name)) return bad;
            for (st.classes.items) |v| if (eq(v, name)) continue :outer;
            try st.classes.append(self.a, name);
        }
    }
    pub fn directive(self: *Parser, s: Str, diagram: enum { flow, state, class, er }) !bool {
        const kind, const rest = word(s);
        const key, const v = word(rest);
        if (starts(s, "accTitle:") or starts(s, "accDescr:")) {
            try self.accessHeading(s);
        } else if (ieq(kind, "classDef")) {
            try self.defs.define(self.a, key, v, self.limits.max_class_defs);
        } else if (ieq(kind, "style")) {
            if (key.len == 0 or v.len == 0) return bad;
            const cls = try self.inlineClass(v);
            var it = std.mem.splitScalar(u8, unquote(key), ',');
            while (it.next()) |name| {
                try self.selectors.append(self.a, trim(name));
                try self.classes(trim(name), cls);
            }
        } else if (diagram == .flow and ieq(kind, "linkStyle")) {
            if (key.len == 0 or v.len == 0) return bad;
            try self.link_rules.append(self.a, .{ .indices = key, .class = try self.inlineClass(v) });
        } else if (ieq(kind, "cssClass") or (ieq(kind, "class") and (diagram != .class or isClassDirective(rest)))) {
            var boundary = rest.len;
            while (boundary > 0 and !std.ascii.isWhitespace(rest[boundary - 1])) boundary -= 1;
            if (boundary == 0) return bad;
            var it = std.mem.splitScalar(u8, unquote(trim(rest[0..boundary])), ',');
            while (it.next()) |name| {
                try self.selectors.append(self.a, trim(name));
                try self.classes(trim(name), trim(rest[boundary..]));
            }
        } else if (oneOf(kind, "link click")) {
            var tail = if (starts(v, "href ")) trim(v[4..]) else v;
            if (!starts(tail, "\"")) return bad;
            const url = try token(&tail);
            if (starts(tail, "\"")) _ = try token(&tail);
            if (tail.len != 0 and !oneOf(tail, "_blank _parent _top _self")) return bad;
            try self.checkLink(url);
            try self.selectors.append(self.a, key);
            (try self.style(key)).href = url;
        } else return false;
        return true;
    }
};

pub const Work = struct {
    // A route may survive its solver's scratch arena. Additional shared
    // owners follow the candidate grids until the selected plan is frozen.
    a: Alloc,
    remaining: usize,
    cancel: ?*const std.atomic.Value(bool) = null,
    candidates: usize = std.math.maxInt(usize),
    stopped: ?enum { search, cells, candidates } = null,
    height_rejected: bool = false,

    pub fn candidate(self: *Work) Err!void {
        try self.check();
        if (self.candidates == 0) {
            self.stopped = .candidates;
            return limit;
        }
        self.candidates -= 1;
    }

    pub fn check(self: *const Work) Err!void {
        if (self.cancel) |flag| if (flag.load(.monotonic)) return limit;
    }

    pub fn step(self: *Work) Err!void {
        if (self.remaining == 0) {
            self.stopped = .search;
            return limit;
        }
        self.remaining -= 1;
        if (self.remaining & 255 == 0) try self.check();
    }
};

/// A layout invocation has no mutable access to the parser or its collections.
pub const Ctx = struct {
    a: Alloc,
    cols: usize,
    rows: usize = std.math.maxInt(usize),
    limits: Limits = .{},
    styles: []const Style = &.{},
    scratch: Alloc = std.heap.page_allocator,
    work: *Work,

    pub fn heightExceeded(self: *const Ctx) Err {
        self.work.height_rejected = true;
        return error.TooWide;
    }

    pub fn checkCells(self: *const Ctx, w: usize, h: usize) Err!usize {
        try self.work.check();
        if (w == 0 or h == 0) return layout;
        if (h > self.limits.max_cells / w) {
            self.work.stopped = .cells;
            return limit;
        }
        return w * h;
    }
};

/// Measure a possible soft wrap without changing hard breaks or splitting words.
pub fn wordWidth(text: Str) ?usize {
    if (find(text, " ") == null or find(text, "\\n") != null) return null;
    const natural = width(text);
    if (natural > 28) return null;
    var words = std.mem.tokenizeScalar(u8, text, ' ');
    var widest: usize = 0;
    while (words.next()) |part| widest = @max(widest, width(part));
    return if (widest > 0 and widest < natural) widest else null;
}

pub fn wrapLines(a: Alloc, text: Str, max_w: usize) Err![]const Str {
    if (find(text, "\\n") == null and width(text) <= max_w) {
        const one = try a.alloc(Str, 1);
        one[0] = text;
        return one;
    }
    var out: List(Str) = .empty;
    var rest = text;
    while (true) {
        const split = find(rest, "\\n");
        const seg = trim(rest[0 .. split orelse rest.len]);
        if (seg.len > 0) {
            try wrapSegment(a, &out, seg, max_w);
        }
        if (split) |i| {
            rest = rest[i + 2 ..];
        } else break;
    }
    if (out.items.len == 0) try out.append(a, text);
    return out.items;
}

fn pushWord(a: Alloc, out: *List(Str), cur: *List(u8), cur_w: *usize, w: Str, max_w: usize, join_space: bool) Err!void {
    const ww = width(w);
    const sep: usize = if (cur_w.* > 0 and join_space) 1 else 0;
    if (cur_w.* > 0 and cur_w.* + sep + ww <= max_w) {
        if (join_space) try cur.append(a, ' ');
        try cur.appendSlice(a, w);
        cur_w.* += sep + ww;
        return;
    }
    if (cur.items.len > 0) {
        try out.append(a, try a.dupe(u8, cur.items));
        cur.clearRetainingCapacity();
        cur_w.* = 0;
    }
    if (ww <= max_w) {
        try cur.appendSlice(a, w);
        cur_w.* = ww;
        return;
    }
    var rem = w;
    while (uni.next(&rem)) |cl| {
        if (cur_w.* > 0 and cur_w.* + cl.cells > max_w) {
            try out.append(a, try a.dupe(u8, cur.items));
            cur.clearRetainingCapacity();
            cur_w.* = 0;
        }
        try cur.appendSlice(a, cl.bytes);
        cur_w.* += cl.cells;
    }
}

fn wrapSegment(a: Alloc, out: *List(Str), seg: Str, max_w: usize) Err!void {
    if (width(seg) <= max_w) {
        try out.append(a, seg);
        return;
    }
    var cur: List(u8) = .empty;
    var cur_w: usize = 0;
    var words = std.mem.tokenizeScalar(u8, seg, ' ');
    while (words.next()) |w| {
        if (width(w) > max_w and find(w, "/") != null) {
            // Split oversized slash-delimited identifiers (e.g. a/b/c) at '/' boundaries.
            var start: usize = 0;
            var first = true;
            for (w, 0..) |ch, i| {
                if (ch == '/') {
                    try pushWord(a, out, &cur, &cur_w, w[start .. i + 1], max_w, first);
                    start = i + 1;
                    first = false;
                }
            }
            if (start < w.len) try pushWord(a, out, &cur, &cur_w, w[start..], max_w, first);
        } else {
            try pushWord(a, out, &cur, &cur_w, w, max_w, true);
        }
    }
    if (cur.items.len > 0) try out.append(a, try a.dupe(u8, cur.items));
}

pub fn measureLines(lines: []const Str) [2]usize {
    var w: usize = 0;
    for (lines) |l| w = @max(w, width(l));
    return .{ w, lines.len };
}

pub fn singleLine(a: Alloc, text: Str) Err!Str {
    if (find(text, "\\n") == null) return text;
    var out: List(u8) = .empty;
    var rest = text;
    while (find(rest, "\\n")) |i| {
        const seg = trim(rest[0..i]);
        if (seg.len > 0) {
            if (out.items.len > 0) try out.append(a, ' ');
            try out.appendSlice(a, seg);
        }
        rest = rest[i + 2 ..];
    }
    const tail = trim(rest);
    if (tail.len > 0) {
        if (out.items.len > 0) try out.append(a, ' ');
        try out.appendSlice(a, tail);
    }
    return if (out.items.len > 0) out.items else text;
}
/// The two arms of an ordinary crossing need no allocation. A real junction
/// can have any number of participants. Extending a set never mutates a
/// previously copied cell or a candidate sharing its tail.
pub const Owners = struct {
    first: Id = .none,
    second: Id = .none,
    more: ?*const Link = null,

    pub const Link = struct { id: Id, next: ?*const Link };

    pub fn add(self: *Owners, a: Alloc, id_: Id) !void {
        if (id_ == .none or id_ == self.first or id_ == self.second) return;
        if (self.first == .none) {
            self.first = id_;
        } else if (self.second == .none) {
            self.second = id_;
        } else {
            var next = self.more;
            while (next) |item| : (next = item.next) if (item.id == id_) return;
            const item = try a.create(Link);
            item.* = .{ .id = id_, .next = self.more };
            self.more = item;
        }
    }

    pub fn same(self: Owners, other: Owners) bool {
        return self.first == other.first and self.second == other.second and self.more == other.more;
    }
};

pub const Cell = struct {
    literal: Str = "",
    stroke: @import("stroke.zig").Stroke = .literal,
    role: Role = .none,
    style_idx: u32 = no_style,
    owners: Owners = .{},
    // The two ports of a self-loop touch the same node. Only the solver
    // knows which one is first in declaration order.
    path_origin: bool = false,
    // Filled only at the start of each run when freezing the winning grid.
    run_length: u8 = 0,

    pub const no_style = std.math.maxInt(u32);

    pub fn style(self: Cell) ?u32 {
        return if (self.style_idx == no_style) null else self.style_idx;
    }

    fn attribute(self: *Cell, owner: Id, previous: Role) void {
        if (owner == .none or self.owners.first == owner) return;
        const prior = if (self.role == .edge and previous == .edge and self.stroke.isCrossing()) self.owners.first else .none;
        self.owners = .{ .first = owner, .second = prior };
    }

    pub fn set(self: *Cell, bytes: Str, role: Role) void {
        self.role = role;
        self.stroke = if (role == .edge or role == .border) .of(bytes) else .literal;
        self.literal = if (self.stroke == .literal) bytes else "";
    }
};
pub const Grid = struct {
    w: usize,
    h: usize,
    cells: []Cell,
    owner: Id = .none,
    overflow: bool = false,
    pub fn init(c: *Ctx, w: usize, h: usize) Err!Grid {
        if (w > c.cols) return error.TooWide;
        const cells = try c.a.alloc(Cell, try c.checkCells(w, h));
        @memset(cells, .{});
        return .{ .w = w, .h = h, .cells = cells };
    }
    pub fn at(g: Grid, x: usize, y: usize) *Cell {
        return &g.cells[y * g.w + x];
    }
    pub fn put(g: *Grid, x: usize, y: usize, bytes: Str, role: Role) void {
        if (x >= g.w or y >= g.h) {
            g.overflow = true;
            return;
        }
        const cell = g.at(x, y);
        const previous = cell.role;
        cell.set(bytes, role);
        cell.attribute(g.owner, previous);
    }
    pub fn shared(g: *Grid, x: usize, y: usize, bytes: Str, role: Role, owners: Owners) void {
        g.put(x, y, bytes, role);
        if (!g.overflow) g.at(x, y).owners = owners;
    }

    pub fn line(g: *Grid, x: usize, end: usize, y: usize, s: Str, role: Role) void {
        if (x >= end) return;
        if (end > g.w or y >= g.h) {
            g.overflow = true;
            return;
        }
        var pen = Cell{};
        pen.set(s, role);

        for (g.cells[y * g.w + x ..][0 .. end - x]) |*cell| {
            const previous = cell.role;
            cell.role = role;
            cell.stroke = pen.stroke;
            cell.literal = pen.literal;
            cell.attribute(g.owner, previous);
        }
    }
    pub fn write(g: *Grid, x: usize, y: usize, s: Str, role: Role) void {
        var buf = s;
        var i = x;
        while (uni.next(&buf)) |cl| {
            if (cl.cells == 0) continue;
            g.put(i, y, cl.bytes, role);
            if (cl.cells == 2) g.put(i + 1, y, "", role);
            i += cl.cells;
        }
    }
    pub fn claim(g: *Grid, x: usize, y: usize, w: usize, h: usize) void {
        if (x > g.w or y > g.h or w > g.w - x or h > g.h - y) {
            g.overflow = true;
            return;
        }
        for (y..y + h) |j| {
            for (g.cells[j * g.w + x ..][0..w]) |*cell| cell.owners = .{ .first = g.owner };
        }
    }

    pub fn markFrame(g: *Grid, c: *Ctx, key: Str, x: usize, y: usize, w: usize, h: usize) void {
        if (key.len == 0 or w < 2 or h < 2) return;
        g.mark(c, key, x, y, w, 1);
        g.mark(c, key, x, y + h - 1, w, 1);
        g.mark(c, key, x, y + 1, 1, h - 2);
        g.mark(c, key, x + w - 1, y + 1, 1, h - 2);
    }
    pub fn stroke(g: *Grid, x: usize, y: usize, bytes: Str, style: ?u32) void {
        g.put(x, y, bytes, .edge);
        if (x < g.w and y < g.h) g.at(x, y).style_idx = style orelse Cell.no_style;
    }
    pub fn caption(g: *Grid, x: usize, y: usize, text: Str, style: ?u32) void {
        g.write(x, y, text, .edgeLabel);
        if (style != null and !g.overflow) for (x..x + width(text)) |i| {
            g.at(i, y).style_idx = style.?;
        };
    }
    pub fn mark(g: *Grid, c: *Ctx, key: Str, x: usize, y: usize, w: usize, h: usize) void {
        if (key.len == 0 or w == 0 or h == 0) return;
        const target = if (eq(key, "@start")) @as(Str, "start") else if (eq(key, "@end")) "end" else key;
        for (c.styles, 0..) |*s, idx| if (eq(s.id, target)) {
            g.applyStyle(@intCast(idx), x, y, w, h);
        };
    }
    pub fn applyStyle(g: *Grid, style: u32, x: usize, y: usize, w: usize, h: usize) void {
        if (x + w > g.w or y + h > g.h) {
            g.overflow = true;
            return;
        }
        for (y..y + h) |j| for (x..x + w) |i| {
            g.at(i, j).style_idx = style;
        };
    }
    pub fn blit(g: *Grid, x: usize, y: usize, src: Grid) void {
        if (src.overflow or x + src.w > g.w or y + src.h > g.h) {
            g.overflow = true;
            return;
        }
        for (0..src.h) |j| @memcpy(g.cells[(y + j) * g.w + x ..][0..src.w], src.cells[j * src.w ..][0..src.w]);
    }
    pub fn frame(g: *Grid, x: usize, y: usize, w: usize, h: usize, shape: Shape) void {
        const chars: [6]Str = switch (shape) {
            .rect => .{ "┌", "┐", "└", "┘", "─", "│" },
            .round => .{ "╭", "╮", "╰", "╯", "─", "│" },
            .diamond => .{ "╔", "╗", "╚", "╝", "═", "║" },
        };
        const r = x + w - 1;
        for ([_]usize{ y, y + h - 1 }, 0..) |j, k| {
            g.put(x, j, chars[2 * k], .border);
            g.line(x + 1, r, j, chars[4], .border);
            g.put(r, j, chars[2 * k + 1], .border);
        }
        for (y + 1..y + h - 1) |j| {
            g.put(x, j, chars[5], .border);
            g.put(r, j, chars[5], .border);
        }
    }
    pub fn node(g: *Grid, x: usize, y: usize, w: usize, name: Str) void {
        g.claim(x, y, w, 3);
        g.frame(x, y, w, 3, .rect);
        g.write(x + (w -| width(name)) / 2, y + 1, name, .text);
    }
    /// Preserve intentional indentation unless the width budget requires trimming it.
    pub fn crop(g: Grid, columns: usize, flush_left: bool) Err!Grid {
        if (g.overflow) return layout;
        var top = g.h;
        var left = g.w;
        var bottom: usize = 0;
        var right: usize = 0;
        for (g.cells, 0..) |cell, i| if (cell.role != .none) {
            const x = i % g.w;
            const y = i / g.w;
            top = @min(top, y);
            left = @min(left, x);
            bottom = y + 1;
            right = @max(right, x + 1);
        };
        if (right <= left or bottom <= top) return layout;
        if (!flush_left and right <= columns) left = 0;
        const w = right - left;
        const h = bottom - top;
        for (0..h) |y| {
            std.mem.copyForwards(Cell, g.cells[y * w ..][0..w], g.cells[(top + y) * g.w + left ..][0..w]);
        }
        return .{ .w = w, .h = h, .cells = g.cells[0 .. w * h] };
    }
    pub fn validate(g: Grid, ctx: *const Ctx) Err!void {
        if (g.overflow) return layout;
        if (g.w > ctx.cols) return error.TooWide;
        if (g.h > ctx.rows) return ctx.heightExceeded();
        if (ctx.styles.len == 0) return;
        // Visibility belongs to this particular plan. A failed attempt, another
        // viewport or a discarded subgraph cannot satisfy this check.
        const visible = try ctx.a.alloc(bool, ctx.styles.len);
        @memset(visible, false);
        for (0..g.h) |y| {
            const cells = g.cells[y * g.w ..][0..g.w];
            var n = cells.len;
            while (n > 0 and cells[n - 1].role == .none) n -= 1;
            for (cells[0..n]) |cell| if (cell.style()) |i| {
                visible[i] = true;
            };
        }
        for (ctx.styles, visible) |st, seen| if (!st.hidden and !seen) return layout;
    }
};
