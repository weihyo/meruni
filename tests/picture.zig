//! Observations used by topology tests. Text and styles are sliced from the
//! public Frame only, never from layout internals or renderer predictions.
const std = @import("std");
const m = @import("../src/meruni.zig");
const Str = []const u8;

const Styled = struct {
    row: usize,
    text: Str,
    role: m.Role,
    classes: []const Str,
    href: ?Str,
};
pub const Picture = struct {
    frame: *m.Frame,
    width: usize,
    lines: []const Str,
    rows: []const m.Line,
    styled: []const Styled,

    pub fn release(self: Picture) void {
        self.frame.release();
    }
};

pub const Case = struct {
    columns: ?usize = null,
    limits: m.Limits = .{},

    fn paint(self: Case, input: Str) m.Outcome(*m.Frame) {
        return m.render(.{ .allocator = std.testing.allocator, .limits = self.limits }, input, .{ .columns = self.columns });
    }
};

pub fn picture(arena: std.mem.Allocator, input: Str, case: Case) !Picture {
    const frame = switch (case.paint(input)) {
        .ok => |f| f,
        .err => |failure| {
            if (failure.reason == .layout_unsupported) return error.LayoutUnsupported;
            std.debug.print("unexpected failure: {any} for {s}\n", .{ failure, input });
            return error.UnexpectedFailure;
        },
    };
    errdefer frame.release();
    var styled: std.ArrayList(Styled) = .empty;
    const lines = try arena.alloc(Str, frame.lines().len);
    for (frame.lines(), 0..) |line, row| {
        lines[row] = line.text;
        for (line.spans) |span| if (span.style) |idx| {
            const style = frame.styles()[idx];
            try styled.append(arena, .{ .row = row, .text = line.text[span.start..span.end], .role = span.role, .classes = style.classes, .href = style.href });
        };
    }
    return .{ .frame = frame, .width = frame.size().width, .lines = lines, .rows = frame.lines(), .styled = styled.items };
}

pub const Reason = std.meta.Tag(@FieldType(m.Failure, "reason"));
pub fn reject(expected: Reason, input: Str, case: Case) !void {
    errdefer std.debug.print("input: {s}\n", .{input});
    switch (case.paint(input)) {
        .ok => |frame| {
            frame.release();
            return error.UnexpectedSuccess;
        },
        .err => |failure| try std.testing.expectEqual(expected, std.meta.activeTag(failure.reason)),
    }
}
