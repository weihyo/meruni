//! Shared native contract. No serialized intermediate and no VM state in the core.
const std = @import("std");
const m = @import("meruni");
const Str = []const u8;
pub const allocator = if (@import("builtin").link_libc) std.heap.c_allocator else std.heap.page_allocator;

pub const Operation = enum {
    parse,
    render,
    layout,
    renderDiagram,
    renderLayout,
    size,
    element,
    elements,
    elementsAt,
    hitTest,
    diagnostics,
    memory,
    close,

    pub fn name(self: Operation) [:0]const u8 {
        return switch (self) {
            .renderDiagram, .renderLayout => "render",
            else => @tagName(self),
        };
    }
    pub fn stage(self: Operation) m.Stage {
        return switch (self) {
            .parse, .render, .elements, .elementsAt => .parse,
            .renderLayout => .render,
            else => .layout,
        };
    }
    pub fn input(self: Operation) bool {
        return self == .parse or self == .render;
    }
    pub fn viewport(self: Operation) bool {
        return self == .layout or self == .render or self == .renderDiagram;
    }
    pub fn paints(self: Operation) bool {
        return self == .render or self == .renderDiagram or self == .renderLayout;
    }
    pub fn numbers(self: Operation) usize {
        return switch (self) {
            .element, .elementsAt => 1,
            .hitTest => 2,
            else => 0,
        };
    }
    pub fn options(self: Operation) bool {
        return self.input() or self.viewport() or self.paints();
    }
};
pub const Kind = enum { module, diagram, layout };
pub fn methods(comptime kind: Kind) []const Operation {
    return switch (kind) {
        .module => &.{ .parse, .render },
        .diagram => &.{ .layout, .renderDiagram, .elements, .elementsAt, .diagnostics, .memory, .close },
        .layout => &.{ .renderLayout, .size, .element, .hitTest, .diagnostics, .memory, .close },
    };
}

pub const Handle = union(enum) {
    empty,
    diagram: *m.Diagram,
    layout: *m.Layout,
    // Temporary owner during conversion. On Lua allocation failure the
    // userdata finalizer remains responsible even if Lua skips Zig defer.
    frame: struct { value: *m.Frame, ansi: ?Str = null },

    pub fn close(self: *Handle) void {
        switch (self.*) {
            .empty => {},
            .diagram => |d| d.release(),
            .layout => |l| l.release(),
            .frame => |f| {
                if (f.ansi) |s| allocator.free(s);
                f.value.release();
            },
        }
        self.* = .empty;
    }
};

pub const Args = struct {
    op: Operation,
    run: m.Run = .{ .allocator = allocator },
    view: m.Viewport = .{},
    source: Str = "",
    coords: [2]usize = .{ 0, 0 },
    palette: ?m.ansi.Palette = null,
    colors: bool = true,

    pub fn hasAxis(self: Args, key: Str) bool {
        return self.op.viewport() and (std.mem.eql(u8, key, "columns") or std.mem.eql(u8, key, "rows"));
    }

    pub fn axis(self: *Args, key: Str, n: f64) bool {
        if (!self.op.viewport()) return false;
        const i = columns(n) orelse return false;
        if (std.mem.eql(u8, key, "columns")) self.view.columns = i else if (std.mem.eql(u8, key, "rows")) self.view.rows = i else return false;
        return true;
    }
};

pub fn columns(n: f64) ?usize {
    if (!std.math.isFinite(n) or n < 0 or n > std.math.maxInt(u32) or @trunc(n) != n) return null;
    return @intFromFloat(n);
}

pub const LimitStatus = enum { ok, unknown, invalid };

pub fn hasLimit(name: Str) bool {
    inline for (@typeInfo(m.Limits).@"struct".field_names) |field_name| {
        if (std.mem.eql(u8, name, field_name)) return true;
    }
    return false;
}

pub fn setLimit(limits: *m.Limits, name: Str, n: f64) LimitStatus {
    const value = columns(n) orelse return .invalid;
    inline for (@typeInfo(m.Limits).@"struct".field_names) |field_name| {
        if (std.mem.eql(u8, name, field_name)) {
            @field(limits.*, field_name) = value;
            return .ok;
        }
    }
    return .unknown;
}

pub fn parsePalette(name: Str) ?m.ansi.Palette {
    if (std.mem.eql(u8, name, "standard")) return .standard;
    if (std.mem.eql(u8, name, "truecolor")) return .truecolor;
    return null;
}

pub fn invalid(h: anytype, op: Operation) !void {
    try fail(h, .{ .stage = op.stage(), .reason = .invalid_argument });
}

pub fn fail(h: anytype, failure: m.Failure) !void {
    try emit(h, .{ .@"error" = failure.info() });
}

fn field(h: anytype, key: Str, value: anytype) !void {
    if (comptime @typeInfo(@TypeOf(value)) == .optional) {
        if (value) |item| try field(h, key, item);
        return;
    }
    if (@TypeOf(value) == m.Id and value == .none) return;
    try h.key(key);
    try emit(h, value);
    try h.set();
}

// Only public, immutable value types cross here. Byte offsets, numeric IDs
// and optional fields have the same meaning on both hosts.
fn emit(h: anytype, value: anytype) !void {
    const T = @TypeOf(value);
    if (T == Str) return h.string(value);
    if (T == []const m.Line and @hasDecl(switch (@typeInfo(@TypeOf(h))) {
        .pointer => |p| p.child,
        else => @TypeOf(h),
    }, "lines")) return h.lines(value);
    if (T == m.Id) return h.number(value.index());
    if (T == m.Span) {
        try h.array(if (value.style != null) 4 else 3);
        try append(h, 0, value.start);
        try append(h, 1, value.end);
        try append(h, 2, value.role);
        if (value.style) |style| try append(h, 3, style);
        return;
    }
    switch (@typeInfo(T)) {
        .int => try h.number(value),
        .@"enum" => try h.string(@tagName(value)),
        .@"struct" => |info| {
            try h.object();
            inline for (info.field_names) |name| try field(h, name, @field(value, name));
        },
        .pointer => |ptr| {
            if (ptr.size == .one) return emit(h, value.*);
            try list(h, value);
        },
        .array => try list(h, &value),
        else => @compileError("not a native value: " ++ @typeName(T)),
    }
}

fn list(h: anytype, values: anytype) !void {
    try h.array(values.len);
    for (values, 0..) |item, i| try append(h, i, item);
}
fn append(h: anytype, index: usize, value: anytype) !void {
    const scope = try h.openScope();
    defer h.closeScope(scope);
    try h.index(index);
    try emit(h, value);
    try h.set();
}

fn frame(h: anytype, temp: *Handle, args: Args, outcome: m.Outcome(*m.Frame)) !void {
    const f = switch (outcome) {
        .err => |failure| return fail(h, failure),
        .ok => |value| value,
    };
    temp.* = .{ .frame = .{ .value = f } };
    defer temp.close();
    if (args.palette) |palette| temp.frame.ansi = m.ansi.format(allocator, f, .{ .palette = palette, .use_class_colors = args.colors }) catch return fail(h, .{ .stage = .render, .reason = .out_of_memory });
    try emit(h, f.view());
    try field(h, "ansi", temp.frame.ansi);
}

pub fn execute(h: anytype, args: Args, receiver: ?*Handle, temp: *Handle) !void {
    const op = args.op;
    const run = args.run;
    switch (op) {
        .parse => return switch (m.parse(run, args.source)) {
            .err => |failure| fail(h, failure),
            .ok => |d| h.publish(temp, .{ .diagram = d }),
        },
        .render => return frame(h, temp, args, m.render(run, args.source, args.view)),
        else => {},
    }
    const handle = receiver orelse return invalid(h, op);
    if (op == .close) {
        handle.close();
        return h.nothing();
    }
    switch (handle.*) {
        .diagram => |doc| switch (op) {
            .layout => switch (doc.layout(run, args.view)) {
                .ok => |l| try h.publish(temp, .{ .layout = l }),
                .err => |failure| try fail(h, failure),
            },
            .renderDiagram => try frame(h, temp, args, doc.render(run, args.view)),
            .elements => try emit(h, doc.elements()),
            .elementsAt => {
                var matches = doc.elementsAt(args.coords[0]);
                try h.array(0);
                var n: usize = 0;
                while (matches.next()) |entry| : (n += 1) try append(h, n, entry.*);
            },
            .diagnostics => try emit(h, doc.diagnostics()),
            .memory => try emit(h, doc.memory()),
            else => try invalid(h, op),
        },
        .layout => |layout| switch (op) {
            .renderLayout => try frame(h, temp, args, layout.render(run)),
            .size => try emit(h, layout.size()),
            .hitTest => try emit(h, layout.hitTest(.{ .x = args.coords[0], .y = args.coords[1] })),
            .element => {
                const p = layout.element(@fromBackingInt(@intCast(args.coords[0]))) orelse return h.nothing();
                try h.object();
                try field(h, "element", p.element.*);
                try field(h, "visibility", p.visibility);
                try h.key("segments");
                try h.array(0);
                if (p.segments) |path| {
                    var it = path;
                    var index: usize = 0;
                    while (it.next()) |segment| : (index += 1) try append(h, index, segment);
                }
                try h.set();
                try h.key("regions");
                try h.array(0);
                var regions = p.regions;
                var i: usize = 0;
                while (regions.next()) |region| : (i += 1) try append(h, i, region);
                try h.set();
            },
            .diagnostics => try emit(h, layout.diagnostics()),
            .memory => try emit(h, layout.memory()),
            else => try invalid(h, op),
        },
        else => try invalid(h, op),
    }
}

test "columns and setLimit enforce nonnegative u32 integers and known limit keys" {
    const t = std.testing;
    try t.expectEqual(@as(?usize, 0), columns(0.0));
    try t.expectEqual(@as(?usize, 0), columns(-0.0));
    try t.expectEqual(@as(?usize, 80), columns(80.0));
    try t.expectEqual(@as(?usize, std.math.maxInt(u32)), columns(@floatFromInt(std.math.maxInt(u32))));
    try t.expectEqual(@as(?usize, null), columns(-1.0));
    try t.expectEqual(@as(?usize, null), columns(1.5));
    try t.expectEqual(@as(?usize, null), columns(@as(f64, std.math.maxInt(u32)) + 1.0));
    try t.expectEqual(@as(?usize, null), columns(std.math.nan(f64)));
    try t.expectEqual(@as(?usize, null), columns(std.math.inf(f64)));

    var limits = m.Limits{};
    try t.expectEqual(LimitStatus.ok, setLimit(&limits, "max_input_bytes", 8192));
    try t.expectEqual(@as(usize, 8192), limits.max_input_bytes);
    try t.expectEqual(LimitStatus.ok, setLimit(&limits, "max_timeline_rows", 300));
    try t.expectEqual(@as(usize, 300), limits.max_timeline_rows);
    try t.expectEqual(LimitStatus.unknown, setLimit(&limits, "no_such_limit", 10));
    try t.expectEqual(LimitStatus.invalid, setLimit(&limits, "max_cells", -5));
    try t.expectEqual(LimitStatus.invalid, setLimit(&limits, "max_cells", 1.25));
    try t.expectEqual(@as(?m.ansi.Palette, .standard), parsePalette("standard"));
    try t.expectEqual(@as(?m.ansi.Palette, .truecolor), parsePalette("truecolor"));
    try t.expectEqual(@as(?m.ansi.Palette, null), parsePalette("ansi256"));
}
