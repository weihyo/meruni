//! Identity is local to one source, never a layout index or a display name.
const std = @import("std");
const Str = []const u8;

pub const Id = enum(u32) {
    none = std.math.maxInt(u32),
    _,

    pub fn index(id: Id) usize {
        return @backingInt(id);
    }
};

pub const Range = extern struct {
    start: usize,
    end: usize,

    pub fn contains(self: Range, byte: usize) bool {
        return byte >= self.start and byte < self.end;
    }
};

pub const Kind = enum {
    node,
    group,
    relationship,
    participant,
    message,
    note,
    divider,
    slice,
    period,
    branch,
    commit,
    task,
    series,
    axis,
    heading,
};

pub const Relationship = struct {
    ends: [2]Id,
    marks: [2]Str = .{ "none", "none" },
    cards: [2]Str = .{ "", "" },
};

pub const Element = struct {
    id: Id,
    kind: Kind,
    key: Str,
    scope: Str = "",
    relation: ?*const Relationship = null,
    representative: Id = .none,
    ranges: []const Range = &.{},
};

pub const Matches = struct {
    rest: []const Element,
    byte: usize,

    pub fn next(self: *Matches) ?*const Element {
        while (self.rest.len != 0) {
            const entry = &self.rest[0];
            self.rest = self.rest[1..];
            for (entry.ranges) |span| if (span.contains(self.byte)) return entry;
        }
        return null;
    }
};

fn offset(parent: Str, part: Str) ?usize {
    const start = @intFromPtr(part.ptr) -% @intFromPtr(parent.ptr);
    if (start > parent.len or part.len > parent.len - start) return null;
    return start;
}

/// A scanner may join physical lines. Keep the original boundaries for each
/// copied piece; a synthesized separator has no source bytes of its own.
pub const Fragment = struct {
    text: Str,
    start: usize,
    // A normalized statement has one known source range, not a byte-wise
    // mapping. Never guess an offset inside the synthetic spelling.
    end: ?usize = null,
};

pub const Builder = struct {
    a: std.mem.Allocator,
    source: Str,
    fragments: std.ArrayList(Fragment) = .empty,
    entries: std.ArrayList(Element) = .empty,
    references: std.ArrayList(struct { id: Id, range: Range }) = .empty,

    pub fn range(self: *const Builder, text: Str) ?Range {
        if (offset(self.source, text)) |start| return .{ .start = start, .end = start + text.len };
        if (text.len == 0) return null;
        var lo: ?usize = null;
        var hi: ?usize = null;
        for (self.fragments.items) |part| {
            if (part.end) |end| {
                if (part.text.ptr == text.ptr and part.text.len == text.len) return .{ .start = part.start, .end = end };
                continue;
            }
            if (offset(part.text, text[0..1])) |i| lo = part.start + i;
            if (offset(part.text, text[text.len - 1 ..])) |i| hi = part.start + i + 1;
        }
        return .{ .start = lo orelse return null, .end = hi orelse return null };
    }

    /// Before finish(), the first reference is the original declaration
    /// or operator, not a selector resolved in the binding pass.
    pub fn firstToken(self: *const Builder, id: Id) Str {
        for (self.references.items) |ref| if (ref.id == id) return self.source[ref.range.start..ref.range.end];
        return "";
    }

    pub fn rewrite(self: *Builder, text: Str, origin: Range) !Str {
        try self.fragments.append(self.a, .{ .text = text, .start = origin.start, .end = origin.end });
        return text;
    }

    pub fn add(self: *Builder, kind: Kind, key: Str, token: Str) !Id {
        if (self.entries.items.len >= Id.none.index()) return error.ResourceLimit;
        const id: Id = @fromBackingInt(@intCast(self.entries.items.len));
        try self.entries.append(self.a, .{ .id = id, .kind = kind, .key = key });
        try self.reference(id, token);
        return id;
    }

    pub fn edge(self: *Builder, kind: Kind, token: Str, rel: Relationship) !Id {
        const id = try self.add(kind, "", token);
        const details = try self.a.create(Relationship);
        details.* = rel;
        self.entries.items[id.index()].relation = details;
        return id;
    }

    pub fn reference(self: *Builder, id: Id, token: Str) !void {
        const span = self.range(token) orelse return;
        // A bare declaration may be both the identifier and the statement.
        if (self.references.getLastOrNull()) |prev| {
            if (prev.id == id and prev.range.start == span.start and prev.range.end == span.end) return;
        }
        try self.references.append(self.a, .{ .id = id, .range = span });
    }

    /// Reconcile forward references that were scoped before later declarations
    /// were known. Keep the first source position, not the declaration order.
    /// Each alias must point directly at its earlier canonical entry.
    pub fn coalesce(self: *Builder, canonical: []Id) void {
        var count: usize = 0;
        for (self.entries.items, canonical, 0..) |entry, *dest, i| {
            if (dest.index() < i) {
                dest.* = canonical[dest.index()];
                continue;
            }
            dest.* = @fromBackingInt(@intCast(count));
            self.entries.items[count] = entry;
            self.entries.items[count].id = dest.*;
            count += 1;
        }
        self.entries.shrinkRetainingCapacity(count);
        for (self.entries.items) |*entry| {
            if (entry.relation) |rel| {
                // Relationships are still private to this builder.
                for (&@constCast(rel).ends) |*id| id.* = canonical[id.index()];
            }
            if (entry.representative != .none) entry.representative = canonical[entry.representative.index()];
        }
        for (self.references.items) |*ref| ref.id = canonical[ref.id.index()];
    }

    fn earlier(_: void, a: Range, b: Range) bool {
        return a.start < b.start or (a.start == b.start and a.end < b.end);
    }

    /// A selector can precede the declarations it binds. Compact ranges
    /// after binding and order them by the original byte offsets.
    pub fn finish(self: *Builder) ![]const Element {
        const entries = self.entries.items;
        const offsets = try self.a.alloc(usize, entries.len);
        @memset(offsets, 0);
        for (self.references.items) |r| offsets[r.id.index()] += 1;
        const ranges = try self.a.alloc(Range, self.references.items.len);
        var cursor: usize = 0;
        for (entries, offsets) |*entry, *size| {
            const end = cursor + size.*;
            entry.ranges = ranges[cursor..end];
            size.* = cursor;
            cursor = end;
        }
        for (self.references.items) |r| {
            const index = &offsets[r.id.index()];
            ranges[index.*] = r.range;
            index.* += 1;
        }
        var start: usize = 0;
        for (offsets) |end| {
            const spans = ranges[start..end];
            if (spans.len > 1 and !std.sort.isSorted(Range, spans, {}, earlier)) std.mem.sort(Range, spans, {}, earlier);
            start = end;
        }
        return entries;
    }
};
