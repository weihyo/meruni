//! Owned, reusable core objects. No returned slice points into a candidate
//! workspace or the caller's input. Each query borrows its receiver.
const std = @import("std");
const c = @import("common.zig");
const Document = @import("document.zig");
const Plan = @import("plan.zig");
const execution = @import("run.zig");
const Storage = execution.Storage;
const source = c.source_map;

pub const Stage = execution.Stage;
pub const Resource = execution.Resource;
pub const Role = c.Role;
pub const Kind = source.Kind;
pub const Run = execution.Run;
pub const Viewport = execution.Viewport;
pub const Failure = execution.Failure;
pub const Outcome = execution.Outcome;
pub const Cancel = execution.Cancel;
pub const Memory = execution.Memory;
pub const Limits = c.Limits;
pub const Hits = Plan.Hits;
pub const Region = Plan.Region;
pub const Segment = Plan.Segment;
pub const Element = source.Element;
pub const Id = source.Id;
pub const Range = source.Range;
pub const Size = Plan.Size;
pub const Point = Plan.Point;
pub const Line = Plan.Line;
pub const Span = Plan.Span;
pub const Notice = c.Notice;

fn cancelled(stage: execution.Stage) Failure {
    return .{ .stage = stage, .reason = .cancelled };
}

pub fn parse(run: Run, input: c.Str) Outcome(*Diagram) {
    if (run.cancelled()) return .{ .err = cancelled(.parse) };
    if (input.len > run.limits.max_input_bytes) return .{ .err = .{ .stage = .parse, .reason = .{ .limit_exceeded = .{ .resource = .input_bytes, .maximum = run.limits.max_input_bytes } } } };
    const state = switch (Storage.create(Diagram.State, run, .parse)) {
        .ok => |s| s,
        .err => |failure| return .{ .err = failure },
    };
    var published = false;
    defer if (!published) Storage.destroy(state);
    const a = state.storage.arena.allocator();
    const bytes = a.dupe(u8, input) catch |err| return .{ .err = Failure.fromError(.parse, err, run, .{}, state.storage.exceeded) };
    var parser = c.Parser.init(a, bytes, run.limits);
    parser.cancel = run.cancel;
    state.doc = Document.parse(&parser) catch |err| {
        var failure = Failure.fromError(.parse, err, run, .{}, state.storage.exceeded);
        if (failure.reason == .cancelled) return .{ .err = failure };
        if (err == error.UnsupportedWidth and !std.unicode.utf8ValidateSlice(bytes)) failure.reason = .invalid_utf8;
        if (err == error.UnsupportedSyntax) {
            failure.range = parser.location;
            failure.reason = switch (parser.problem) {
                .unsafe_link => .unsafe_link,
                .unsupported => .unsupported_syntax,
                .unresolved => .unresolved_reference,
                .endpoint => .{ .invalid_syntax = .endpoint },
                .statement => .{ .invalid_syntax = .statement },
            };
        }
        return .{ .err = failure };
    };
    if (run.cancelled()) return .{ .err = cancelled(.parse) };
    state.refs = .init(1);
    state.input = bytes;
    published = true;
    return .{ .ok = @ptrCast(state) };
}

pub fn render(run: Run, input: c.Str, viewport: Viewport) Outcome(*Frame) {
    const diagram = switch (parse(run, input)) {
        .ok => |d| d,
        .err => |failure| return .{ .err = failure },
    };
    defer diagram.release();
    return diagram.render(run, viewport);
}

pub const Diagram = opaque {
    const State = struct {
        storage: Storage,
        refs: std.atomic.Value(usize),
        input: c.Str,
        doc: Document,
    };

    fn data(self: *Diagram) *State {
        return @ptrCast(@alignCast(self));
    }

    pub fn memory(self: *Diagram) Memory {
        return self.data().storage.memory();
    }

    pub fn release(self: *Diagram) void {
        const state = self.data();
        if (state.refs.fetchSub(1, .acq_rel) == 1) Storage.destroy(state);
    }

    pub fn inputBytes(self: *Diagram) c.Str {
        return self.data().input;
    }

    pub fn elements(self: *Diagram) []const Element {
        return self.data().doc.elements;
    }

    pub fn elementsAt(self: *Diagram, byte: usize) source.Matches {
        return .{ .rest = self.elements(), .byte = byte };
    }

    pub fn diagnostics(self: *Diagram) []const Notice {
        return self.data().doc.notices;
    }

    pub fn layout(self: *Diagram, run: Run, viewport: Viewport) Outcome(*Layout) {
        const state = switch (Storage.create(Layout.State, run, .layout)) {
            .ok => |s| s,
            .err => |failure| return .{ .err = failure },
        };
        var published = false;
        defer if (!published) Storage.destroy(state);
        var workspace = std.heap.ArenaAllocator.init(state.storage.bounded());
        defer workspace.deinit();
        var work = c.Work{ .a = workspace.allocator(), .remaining = run.limits.max_search_steps, .candidates = run.limits.max_candidates, .cancel = run.cancel };
        var ctx = c.Ctx{
            .a = workspace.allocator(),
            .scratch = state.storage.bounded(),
            .cols = viewport.columns orelse std.math.maxInt(usize),
            .rows = viewport.rows orelse std.math.maxInt(usize),
            .limits = run.limits,
            .work = &work,
        };
        const grid = self.data().doc.layout(&ctx) catch |err| {
            if (run.cancelled()) return .{ .err = cancelled(.layout) };
            var failure = Failure.fromError(.layout, err, run, viewport, state.storage.exceeded);
            if (err == error.TooWide and work.height_rejected) failure.reason = .{ .no_fit = .{ .rows = viewport.rows } };
            if (err == error.TooWide and !work.height_rejected and viewport.columns != null) failure.reason = .{ .no_fit = .{ .columns = viewport.columns } };
            if (err == c.limit or err == error.TooWide or err == c.layout) if (work.stopped) |stopped| {
                failure.reason = .{ .limit_exceeded = switch (stopped) {
                    .candidates => .{ .resource = .candidates, .maximum = run.limits.max_candidates },
                    .search => .{ .resource = .search_steps, .maximum = run.limits.max_search_steps },
                    .cells => .{ .resource = .cells, .maximum = run.limits.max_cells },
                } };
            };
            return .{ .err = failure };
        };
        state.plan = Plan.freeze(state.storage.arena.allocator(), grid, &work) catch |err| return .{ .err = Failure.fromError(.layout, err, run, viewport, state.storage.exceeded) };
        if (run.cancelled()) return .{ .err = cancelled(.layout) };
        _ = self.data().refs.fetchAdd(1, .monotonic);
        state.diagram = self;
        published = true;
        return .{ .ok = @ptrCast(state) };
    }

    pub fn render(self: *Diagram, run: Run, viewport: Viewport) Outcome(*Frame) {
        const placement = switch (self.layout(run, viewport)) {
            .ok => |l| l,
            .err => |failure| return .{ .err = failure },
        };
        defer placement.release();
        return placement.render(run);
    }
};

pub const Layout = opaque {
    const State = struct { storage: Storage, diagram: *Diagram, plan: Plan };
    pub const Placement = struct {
        element: *const Element,
        regions: Plan.Regions,
        segments: ?Plan.Segments,
        visibility: enum { visible, collapsed, hidden },
    };

    fn data(self: *Layout) *State {
        return @ptrCast(@alignCast(self));
    }

    pub fn memory(self: *Layout) Memory {
        return self.data().storage.memory();
    }

    pub fn release(self: *Layout) void {
        const state = self.data();
        state.diagram.release();
        Storage.destroy(state);
    }

    pub fn size(self: *Layout) Size {
        return self.data().plan.size;
    }

    pub fn hitTest(self: *Layout, point: Point) Plan.Hits {
        return self.data().plan.hitTest(point);
    }

    pub fn element(self: *Layout, id: Id) ?Placement {
        const state = self.data();
        const entries = state.diagram.elements();
        if (id.index() >= entries.len) return null;
        const entry = &entries[id.index()];
        const regions = state.plan.regions(id);
        var probe = regions;
        return .{
            .element = entry,
            .regions = regions,
            .segments = state.plan.segments(id, entries),
            .visibility = if (entry.representative != .none) .collapsed else if (probe.next() == null) .hidden else .visible,
        };
    }

    pub fn diagnostics(self: *Layout) []const Notice {
        return self.data().diagram.diagnostics();
    }

    pub fn render(self: *Layout, run: Run) Outcome(*Frame) {
        const state = switch (Storage.create(Frame.State, run, .render)) {
            .ok => |s| s,
            .err => |failure| return .{ .err = failure },
        };
        var published = false;
        defer if (!published) Storage.destroy(state);
        state.build(self.data(), run) catch |err| return .{ .err = Failure.fromError(.render, err, run, .{}, state.storage.exceeded) };
        if (run.cancelled()) return .{ .err = cancelled(.render) };
        published = true;
        return .{ .ok = @ptrCast(state) };
    }
};

pub const Frame = opaque {
    pub const Style = struct { classes: []const c.Str, href: ?c.Str };
    pub const Definition = struct { name: c.Str, properties: []const [2]c.Str };
    const State = struct {
        storage: Storage,
        dimensions: Size,
        lines: []const Line,
        styles: []const Style,
        definitions: []const Definition,
        notices: []const Notice,

        fn build(self: *State, layout: *const Layout.State, run: Run) !void {
            const a = self.storage.arena.allocator();
            self.dimensions = layout.plan.size;
            self.lines = try layout.plan.rasterize(a, run);
            const doc = &layout.diagram.data().doc;
            const slots = try a.alloc(Style, doc.styles.len);
            for (slots, doc.styles) |*style, slot| {
                const names = try a.alloc(c.Str, slot.classes.items.len);
                for (names, slot.classes.items) |*name, raw| name.* = try a.dupe(u8, raw);
                style.* = .{ .classes = names, .href = if (slot.href) |url| try a.dupe(u8, url) else null };
            }
            self.styles = slots;
            const defs = try a.alloc(Definition, doc.defs.entries.items.len);
            for (defs, doc.defs.entries.items) |*def, entry| {
                const props = try a.alloc([2]c.Str, entry.props.items.len);
                for (props, entry.props.items) |*prop, kv| prop.* = .{ try a.dupe(u8, kv[0]), try a.dupe(u8, kv[1]) };
                def.* = .{ .name = try a.dupe(u8, entry.name), .properties = props };
            }
            self.definitions = defs;
            const notices = try a.dupe(Notice, doc.notices);
            for (notices) |*notice| notice.message = try a.dupe(u8, notice.message);
            self.notices = notices;
        }
    };

    fn data(self: *Frame) *State {
        return @ptrCast(@alignCast(self));
    }

    pub fn memory(self: *Frame) Memory {
        return self.data().storage.memory();
    }

    pub fn release(self: *Frame) void {
        Storage.destroy(self.data());
    }

    pub fn size(self: *Frame) Size {
        return self.data().dimensions;
    }

    pub const View = struct {
        width: usize,
        height: usize,
        lines: []const Line,
        styles: []const Style,
        definitions: []const Definition,
        diagnostics: []const Notice,
    };

    pub fn view(self: *Frame) View {
        const dims = self.size();
        return .{ .width = dims.width, .height = dims.height, .lines = self.lines(), .styles = self.styles(), .definitions = self.definitions(), .diagnostics = self.diagnostics() };
    }

    pub fn lines(self: *Frame) []const Line {
        return self.data().lines;
    }

    pub fn styles(self: *Frame) []const Style {
        return self.data().styles;
    }

    pub fn definitions(self: *Frame) []const Definition {
        return self.data().definitions;
    }

    pub fn diagnostics(self: *Frame) []const Notice {
        return self.data().notices;
    }
};
