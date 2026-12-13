const std = @import("std");
const meruni = @import("meruni");

pub fn main() !void {
    const run = meruni.Run{ .allocator = std.heap.page_allocator };
    const source = "flowchart LR; A[客户端] -->|请求| B[服务端]";
    const doc = switch (meruni.parse(run, source)) {
        .ok => |d| d,
        .err => |e| return report(e),
    };
    defer doc.release();

    for ([_]usize{ 27, 26 }) |columns| {
        const layout = switch (doc.layout(run, .{ .columns = columns, .rows = 3 })) {
            .ok => |l| l,
            .err => |e| return report(e),
        };
        defer layout.release();
        const size = layout.size();
        std.debug.print("{d} × {d}\n", .{ size.width, size.height });

        const frame = switch (layout.render(run)) {
            .ok => |f| f,
            .err => |e| return report(e),
        };
        defer frame.release();
        for (frame.lines()) |line| std.debug.print("{s}\n", .{line.text});
    }
}

fn report(failure: meruni.Failure) error{RenderFailed} {
    std.debug.print("{s}\n", .{failure.info().code});
    return error.RenderFailed;
}
