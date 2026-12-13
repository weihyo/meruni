//! Stage-local allocation and failure reporting. Allocators never escape into
//! another stage; the retained arena and temporary arenas share one byte cap.
const std = @import("std");
const c = @import("common.zig");
const Allocator = std.mem.Allocator;
const Alignment = std.mem.Alignment;

pub const Cancel = std.atomic.Value(bool);
pub const Stage = enum { parse, layout, render };
pub const Viewport = struct { columns: ?usize = null, rows: ?usize = null };
pub const Run = struct {
    allocator: Allocator,
    limits: c.Limits = .{},

    cancel: ?*const Cancel = null,

    pub fn cancelled(run: Run) bool {
        return if (run.cancel) |flag| flag.load(.monotonic) else false;
    }
};

pub const Resource = enum { input_bytes, memory_bytes, output_bytes, candidates, cells, search_steps, elements, nodes, edges, scopes, participants, sequence_items, activations, pie_slices, class_defs, timeline_rows, mindmap_nodes, mindmap_depth, git_branches, git_commits, box_members, gantt_tasks, xy_points, nesting, regions, series };

pub const Failure = struct {
    stage: Stage,
    range: ?c.source_map.Range = null,
    reason: union(enum) {
        invalid_argument,
        invalid_utf8,
        unresolved_reference,
        unsafe_text,
        unsafe_link,
        invalid_syntax: enum { statement, endpoint },
        unsupported_syntax,
        no_fit: Viewport,
        layout_unsupported,
        limit_exceeded: struct {
            resource: Resource,
            maximum: ?usize = null,
        },
        cancelled,
        out_of_memory,
        internal_error,
    },

    pub const Info = struct {
        stage: Stage,
        code: c.Str,
        message: c.Str,
        range: ?c.source_map.Range,
        expected: ?c.Str = null,
        resource: ?Resource = null,
        maximum: ?usize = null,
        columns: ?usize = null,
        rows: ?usize = null,
    };

    pub fn info(self: Failure) Info {
        var result = Info{ .stage = self.stage, .code = @tagName(self.reason), .range = self.range, .message = switch (self.reason) {
            .invalid_argument => "invalid argument or closed handle",
            .invalid_utf8 => "invalid UTF-8",
            .unsafe_text => "text contains control or direction formatting characters",
            .unsafe_link => "unsafe link",
            .invalid_syntax => "invalid Mermaid syntax",
            .unsupported_syntax => "unsupported Mermaid syntax",
            .unresolved_reference => "unresolved reference",
            .no_fit => "the figure does not fit without truncating content",
            .layout_unsupported => "cannot preserve all connections and labels",
            .limit_exceeded => "resource limit exceeded",
            .cancelled => "operation cancelled",
            .out_of_memory => "allocation failed",
            .internal_error => "inconsistent diagram geometry",
        } };
        switch (self.reason) {
            .invalid_syntax => |expected| result.expected = @tagName(expected),
            .limit_exceeded => |limit| {
                result.resource = limit.resource;
                result.maximum = limit.maximum;
            },
            .no_fit => |view| {
                result.columns = view.columns;
                result.rows = view.rows;
            },
            else => {},
        }
        return result;
    }

    pub fn fromError(stage: Stage, err: c.Err, run: Run, viewport: Viewport, exceeded: bool) Failure {
        if (run.cancelled()) return .{ .stage = stage, .reason = .cancelled };
        return .{ .stage = stage, .reason = switch (err) {
            error.OutOfMemory => if (exceeded) .{ .limit_exceeded = .{ .resource = .memory_bytes, .maximum = run.limits.max_bytes } } else .out_of_memory,
            error.LimitNodes => .{ .limit_exceeded = .{ .resource = .nodes, .maximum = run.limits.max_nodes } },
            error.LimitEdges => .{ .limit_exceeded = .{ .resource = .edges, .maximum = run.limits.max_edges } },
            error.LimitScopes => .{ .limit_exceeded = .{ .resource = .scopes, .maximum = run.limits.max_scopes } },
            error.LimitParticipants => .{ .limit_exceeded = .{ .resource = .participants, .maximum = run.limits.max_participants } },
            error.LimitSequenceItems => .{ .limit_exceeded = .{ .resource = .sequence_items, .maximum = run.limits.max_sequence_items } },
            error.LimitActivations => .{ .limit_exceeded = .{ .resource = .activations, .maximum = run.limits.max_activations } },
            error.LimitPieSlices => .{ .limit_exceeded = .{ .resource = .pie_slices, .maximum = run.limits.max_pie_slices } },
            error.LimitClassDefs => .{ .limit_exceeded = .{ .resource = .class_defs, .maximum = run.limits.max_class_defs } },
            error.LimitTimelineRows => .{ .limit_exceeded = .{ .resource = .timeline_rows, .maximum = run.limits.max_timeline_rows } },
            error.LimitMindmapNodes => .{ .limit_exceeded = .{ .resource = .mindmap_nodes, .maximum = run.limits.max_mindmap_nodes } },
            error.LimitMindmapDepth => .{ .limit_exceeded = .{ .resource = .mindmap_depth, .maximum = run.limits.max_mindmap_depth } },
            error.LimitGitBranches => .{ .limit_exceeded = .{ .resource = .git_branches, .maximum = run.limits.max_git_branches } },
            error.LimitGitCommits => .{ .limit_exceeded = .{ .resource = .git_commits, .maximum = run.limits.max_git_commits } },
            error.LimitBoxMembers => .{ .limit_exceeded = .{ .resource = .box_members, .maximum = run.limits.max_box_members } },
            error.LimitGanttTasks => .{ .limit_exceeded = .{ .resource = .gantt_tasks, .maximum = run.limits.max_gantt_tasks } },
            error.LimitXyPoints => .{ .limit_exceeded = .{ .resource = .xy_points, .maximum = run.limits.max_xy_points } },
            error.FlowDepth => .{ .limit_exceeded = .{ .resource = .nesting, .maximum = 12 } },
            error.StateDepth => .{ .limit_exceeded = .{ .resource = .nesting, .maximum = 10 } },
            error.StateRegions => .{ .limit_exceeded = .{ .resource = .regions, .maximum = 8 } },
            error.Series => .{ .limit_exceeded = .{ .resource = .series, .maximum = 8 } },
            error.ResourceLimit => .{ .limit_exceeded = if (stage == .render)
                .{ .resource = .output_bytes, .maximum = run.limits.max_output_bytes }
            else
                .{ .resource = .elements } },
            error.UnsupportedWidth => .unsafe_text,
            error.UnsupportedSyntax => if (stage == .parse) .{ .invalid_syntax = .statement } else .internal_error,
            error.TooWide => .{ .no_fit = viewport },
            error.LayoutUnsupported => .layout_unsupported,
        } };
    }
};

pub fn Outcome(comptime T: type) type {
    return union(enum) { ok: T, err: Failure };
}

pub const Memory = extern struct { peak: usize, retained: usize };

/// Lives inside the stable allocation of its owning handle. Refusing a
/// reservation is distinguishable from the backing allocator running dry.
pub const Storage = struct {
    backing: Allocator,
    maximum: usize,
    remaining: usize,
    peak: usize,
    exceeded: bool = false,
    arena: std.heap.ArenaAllocator,

    pub fn create(comptime T: type, run: Run, comptime stage: Stage) Outcome(*T) {
        if (run.cancelled()) return .{ .err = .{ .stage = stage, .reason = .cancelled } };
        if (@sizeOf(T) > run.limits.max_bytes) return .{ .err = .{ .stage = stage, .reason = .{ .limit_exceeded = .{ .resource = .memory_bytes, .maximum = run.limits.max_bytes } } } };
        const obj = run.allocator.create(T) catch return .{ .err = .{ .stage = stage, .reason = .out_of_memory } };
        obj.storage = .{ .backing = run.allocator, .maximum = run.limits.max_bytes, .remaining = run.limits.max_bytes - @sizeOf(T), .peak = @sizeOf(T), .arena = undefined };
        obj.storage.arena = .init(obj.storage.bounded());
        return .{ .ok = obj };
    }

    pub fn destroy(obj: anytype) void {
        const allocator = obj.storage.backing;
        obj.storage.arena.deinit();
        allocator.destroy(obj);
    }

    pub fn memory(self: *const Storage) Memory {
        return .{ .peak = self.peak, .retained = self.maximum - self.remaining };
    }

    pub fn bounded(self: *Storage) Allocator {
        return .{ .ptr = self, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = Allocator.noRemap, .free = free } };
    }

    fn alloc(ptr: *anyopaque, n: usize, alignment: Alignment, ra: usize) ?[*]u8 {
        const self: *Storage = @ptrCast(@alignCast(ptr));
        if (n > self.remaining) {
            self.exceeded = true;
            return null;
        }
        const result = self.backing.rawAlloc(n, alignment, ra) orelse return null;
        self.remaining -= n;
        self.peak = @max(self.peak, self.maximum - self.remaining);
        return result;
    }

    fn resize(ptr: *anyopaque, old: []u8, alignment: Alignment, n: usize, ra: usize) bool {
        const self: *Storage = @ptrCast(@alignCast(ptr));
        if (n > self.remaining + old.len or !self.backing.rawResize(old, alignment, n, ra)) return false;
        self.remaining = self.remaining + old.len - n;
        self.peak = @max(self.peak, self.maximum - self.remaining);
        return true;
    }

    fn free(ptr: *anyopaque, buf: []u8, alignment: Alignment, ra: usize) void {
        const self: *Storage = @ptrCast(@alignCast(ptr));
        self.backing.rawFree(buf, alignment, ra);
        self.remaining += buf.len;
    }
};
