//! See include/meruni.h. Getters borrow slices directly from immutable objects.
const std = @import("std");
const m = @import("meruni");
const heap = std.heap.c_allocator;
const none = std.math.maxInt(u32);
const empty_range = m.Range{ .start = 0, .end = 0 };
const String = extern struct { ptr: [*]const u8, len: usize };
fn string(s: []const u8) String {
    return .{ .ptr = s.ptr, .len = s.len };
}
const Options = extern struct {
    limits: m.Limits = .{},
    cancel: ?*const m.Cancel = null,
    columns: usize = 0,
    rows: usize = 0,
    has_columns: u8 = 0,
    has_rows: u8 = 0,

    fn run(opt: *const Options) m.Run {
        return .{ .allocator = heap, .limits = opt.limits, .cancel = opt.cancel };
    }
    fn viewport(opt: *const Options) m.Viewport {
        return .{ .columns = if (opt.has_columns != 0) opt.columns else null, .rows = if (opt.has_rows != 0) opt.rows else null };
    }
};

const Failure = extern struct {
    stage: String,
    code: String,
    message: String,
    expected: String,
    resource: String,
    range: m.Range,
    maximum: usize,
    columns: usize,
    rows: usize,
    has_range: u8,
    has_maximum: u8,
    has_columns: u8,
    has_rows: u8,
};

export fn meruni_options_init(out: *Options) void {
    out.* = .{};
}
export fn meruni_cancel_create() ?*m.Cancel {
    const flag = heap.create(m.Cancel) catch return null;
    flag.* = .init(false);
    return flag;
}
export fn meruni_cancel_request(flag: *m.Cancel) void {
    flag.store(true, .monotonic);
}
export fn meruni_cancel_release(flag: ?*m.Cancel) void {
    if (flag) |f| heap.destroy(f);
}

fn fail(err: ?*Failure, failure: m.Failure) c_int {
    if (err) |dst| {
        const f = failure.info();
        dst.* = .{
            .stage = string(@tagName(f.stage)),
            .code = string(f.code),
            .message = string(f.message),
            .expected = string(f.expected orelse ""),
            .resource = string(if (f.resource) |r| @tagName(r) else ""),
            .range = f.range orelse empty_range,
            .maximum = f.maximum orelse 0,
            .columns = f.columns orelse 0,
            .rows = f.rows orelse 0,
            .has_range = @intFromBool(f.range != null),
            .has_maximum = @intFromBool(f.maximum != null),
            .has_columns = @intFromBool(f.columns != null),
            .has_rows = @intFromBool(f.rows != null),
        };
    }
    return 0;
}

fn create(comptime op: enum { parse, layout, frame, render, reflow }, input: anytype, len: usize, options: ?*const Options, output: anytype, err: ?*Failure) c_int {
    const stage: m.Stage = switch (op) {
        .parse, .render => .parse,
        .layout, .reflow => .layout,
        .frame => .render,
    };
    const invalid = m.Failure{ .stage = stage, .reason = .invalid_argument };
    const out = output orelse return fail(err, invalid);
    out.* = null;
    const value = input orelse return fail(err, invalid);
    const opt = options orelse &Options{};
    if (opt.has_columns > 1 or opt.has_rows > 1) return fail(err, invalid);
    const run = opt.run();
    if (op == .parse or op == .render) {
        if (len > run.limits.max_input_bytes) return fail(err, .{ .stage = .parse, .reason = .{ .limit_exceeded = .{ .resource = .input_bytes, .maximum = run.limits.max_input_bytes } } });
    }
    const result = switch (op) {
        .parse => m.parse(run, value[0..len]),
        .render => m.render(run, value[0..len], opt.viewport()),
        .layout => value.layout(run, opt.viewport()),
        .reflow => value.render(run, opt.viewport()),
        .frame => value.render(run),
    };
    switch (result) {
        .err => |failure| return fail(err, failure),
        .ok => |handle| out.* = handle,
    }
    return 1;
}
export fn meruni_parse(input: ?[*]const u8, len: usize, opt: ?*const Options, out: ?*?*m.Diagram, err: ?*Failure) c_int {
    return create(.parse, input, len, opt, out, err);
}
export fn meruni_render(input: ?[*]const u8, len: usize, opt: ?*const Options, out: ?*?*m.Frame, err: ?*Failure) c_int {
    return create(.render, input, len, opt, out, err);
}
export fn meruni_layout_create(doc: ?*m.Diagram, opt: ?*const Options, out: ?*?*m.Layout, err: ?*Failure) c_int {
    return create(.layout, doc, 0, opt, out, err);
}
export fn meruni_diagram_render(doc: ?*m.Diagram, opt: ?*const Options, out: ?*?*m.Frame, err: ?*Failure) c_int {
    return create(.reflow, doc, 0, opt, out, err);
}
export fn meruni_frame_create(layout: ?*m.Layout, opt: ?*const Options, out: ?*?*m.Frame, err: ?*Failure) c_int {
    return create(.frame, layout, 0, opt, out, err);
}

const Diagnostic = extern struct { kind: String, message: String, range: m.Range, has_range: u8 };
fn diagnostic(items: []const m.Notice, i: usize, out: *Diagnostic) c_int {
    if (i >= items.len) return 0;
    const n = items[i];
    out.* = .{ .kind = string(@tagName(n.kind)), .message = string(n.message), .range = n.range orelse empty_range, .has_range = @intFromBool(n.range != null) };
    return 1;
}
export fn meruni_diagram_release(obj: ?*m.Diagram) void {
    if (obj) |o| o.release();
}
export fn meruni_diagram_memory(obj: *m.Diagram) m.Memory {
    return obj.memory();
}
export fn meruni_diagram_diagnostic(obj: *m.Diagram, i: usize, out: *Diagnostic) c_int {
    return diagnostic(obj.diagnostics(), i, out);
}
export fn meruni_layout_release(obj: ?*m.Layout) void {
    if (obj) |o| o.release();
}
export fn meruni_layout_memory(obj: *m.Layout) m.Memory {
    return obj.memory();
}
export fn meruni_layout_diagnostic(obj: *m.Layout, i: usize, out: *Diagnostic) c_int {
    return diagnostic(obj.diagnostics(), i, out);
}
export fn meruni_frame_release(obj: ?*m.Frame) void {
    if (obj) |o| o.release();
}
export fn meruni_frame_memory(obj: *m.Frame) m.Memory {
    return obj.memory();
}
export fn meruni_frame_diagnostic(obj: *m.Frame, i: usize, out: *Diagnostic) c_int {
    return diagnostic(obj.diagnostics(), i, out);
}
const Element = extern struct {
    id: u32,
    representative: u32,
    ends: [2]u32,
    kind: String,
    key: String,
    scope: String,
    marks: [2]String,
    cards: [2]String,
    ranges: [*]const m.Range,
    range_count: usize,
    visibility: String,
};
fn element(e: *const m.Element, out: *Element) c_int {
    out.* = .{
        .id = @backingInt(e.id),
        .representative = @backingInt(e.representative),
        .ends = @splat(none),
        .kind = string(@tagName(e.kind)),
        .key = string(e.key),
        .scope = string(e.scope),
        .marks = @splat(string("")),
        .cards = @splat(string("")),
        .ranges = e.ranges.ptr,
        .range_count = e.ranges.len,
        .visibility = string(""),
    };
    if (e.relation) |rel| for (0..2) |i| {
        out.ends[i] = @backingInt(rel.ends[i]);
        out.marks[i] = string(rel.marks[i]);
        out.cards[i] = string(rel.cards[i]);
    };
    return 1;
}
export fn meruni_diagram_source(d: *m.Diagram) String {
    return string(d.inputBytes());
}
export fn meruni_diagram_count(d: *m.Diagram) usize {
    return d.elements().len;
}
export fn meruni_diagram_element(d: *m.Diagram, id: u32, out: *Element) c_int {
    if (id >= d.elements().len) return 0;
    return element(&d.elements()[id], out);
}
export fn meruni_diagram_next_at(d: *m.Diagram, byte: usize, cursor: *usize, out: *Element) c_int {
    var matches = d.elementsAt(byte);
    if (cursor.* >= matches.rest.len) return 0;
    matches.rest = matches.rest[cursor.*..];
    const e = matches.next() orelse return 0;
    cursor.* = e.id.index() + 1;
    return element(e, out);
}

const Cursor = extern struct { row: usize, op: usize };
const Region = extern struct { rect: @FieldType(m.Region, "rect"), role: String };
const Hits = extern struct { role: String, ids: [*]const u32, count: usize };
export fn meruni_layout_size(l: *m.Layout) m.Size {
    return l.size();
}
export fn meruni_layout_element(l: *m.Layout, id: u32, out: *Element) c_int {
    const p = l.element(@fromBackingInt(@intCast(id))) orelse return 0;
    _ = element(p.element, out);
    out.visibility = string(@tagName(p.visibility));
    return 1;
}
export fn meruni_layout_next_region(l: *m.Layout, id: u32, cursor: *Cursor, out: *Region) c_int {
    const p = l.element(@fromBackingInt(@intCast(id))) orelse return 0;
    var it = p.regions;
    it.y = cursor.row;
    it.index = cursor.op;
    const r = it.next() orelse return 0;
    cursor.* = .{ .row = it.y, .op = it.index };
    out.* = .{ .rect = r.rect, .role = string(@tagName(r.role)) };
    return 1;
}
const PathCursor = extern struct {
    x: usize,
    y: usize,
    remaining: usize,
    direction: u8,
    state: u8,
};
export fn meruni_layout_next_segment(l: *m.Layout, id: u32, cursor: *PathCursor, out: *m.Segment) c_int {
    const p = l.element(@fromBackingInt(@intCast(id))) orelse return 0;
    var it = p.segments orelse return 0;
    if (cursor.state != 0) {
        const size = l.size();
        if (cursor.state != 1 or cursor.x >= size.width or cursor.y >= size.height or cursor.direction > 3 or cursor.remaining > it.remaining) return 0;
        it.current = .{ .x = cursor.x, .y = cursor.y };
        it.direction = @intCast(cursor.direction);
        it.remaining = cursor.remaining;
        it.started = true;
    }
    out.* = it.next() orelse return 0;
    if (it.current) |pt| {
        cursor.* = .{ .x = pt.x, .y = pt.y, .remaining = it.remaining, .direction = it.direction, .state = 1 };
    } else cursor.state = 2;
    return 1;
}
export fn meruni_layout_hit(l: *m.Layout, x: usize, y: usize) Hits {
    const hit = l.hitTest(.{ .x = x, .y = y });
    return .{ .role = string(@tagName(hit.role)), .ids = @ptrCast(hit.ids.ptr), .count = hit.ids.len };
}

const Line = extern struct { text: String, span_count: usize };
const Span = extern struct { start: usize, end: usize, role: String, style: u32 };
const Style = extern struct { href: String, class_count: usize };
const Definition = extern struct { name: String, property_count: usize };
const Property = extern struct { name: String, value: String };
export fn meruni_frame_size(f: *m.Frame) m.Size {
    return f.size();
}
export fn meruni_frame_line(f: *m.Frame, row: usize, out: *Line) c_int {
    if (row >= f.lines().len) return 0;
    const line = f.lines()[row];
    out.* = .{ .text = string(line.text), .span_count = line.spans.len };
    return 1;
}
export fn meruni_frame_span(f: *m.Frame, row: usize, i: usize, out: *Span) c_int {
    if (row >= f.lines().len or i >= f.lines()[row].spans.len) return 0;
    const span = f.lines()[row].spans[i];
    out.* = .{ .start = span.start, .end = span.end, .role = string(@tagName(span.role)), .style = span.style orelse none };
    return 1;
}
export fn meruni_frame_style_count(f: *m.Frame) usize {
    return f.styles().len;
}
export fn meruni_frame_style(f: *m.Frame, i: usize, out: *Style) c_int {
    if (i >= f.styles().len) return 0;
    const s = f.styles()[i];
    out.* = .{ .href = string(s.href orelse ""), .class_count = s.classes.len };
    return 1;
}
export fn meruni_frame_class(f: *m.Frame, i: usize, j: usize, out: *String) c_int {
    if (i >= f.styles().len or j >= f.styles()[i].classes.len) return 0;
    out.* = string(f.styles()[i].classes[j]);
    return 1;
}
export fn meruni_frame_definition_count(f: *m.Frame) usize {
    return f.definitions().len;
}
export fn meruni_frame_definition(f: *m.Frame, i: usize, out: *Definition) c_int {
    if (i >= f.definitions().len) return 0;
    const d = f.definitions()[i];
    out.* = .{ .name = string(d.name), .property_count = d.properties.len };
    return 1;
}
export fn meruni_frame_property(f: *m.Frame, i: usize, j: usize, out: *Property) c_int {
    if (i >= f.definitions().len or j >= f.definitions()[i].properties.len) return 0;
    const kv = f.definitions()[i].properties[j];
    out.* = .{ .name = string(kv[0]), .value = string(kv[1]) };
    return 1;
}
