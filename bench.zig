//! Time parsing, layout, span construction and release. Inputs are embedded
//! before the timed region; neither host conversion nor JSON is included.
const std = @import("std");
const core = @import("meruni");
const Str = []const u8;

fn once(source: Str, columns: ?usize) !usize {
    const frame = try take(core.render(run, source, .{ .columns = columns }));
    defer frame.release();
    std.mem.doNotOptimizeAway(frame.lines());
    return frame.size().width;
}

fn measure(io: std.Io, name: Str, source: Str, columns: ?usize) !void {
    const view = core.Viewport{ .columns = columns };
    const doc = try take(core.parse(run, source));
    defer doc.release();
    const layout = try take(doc.layout(run, view));
    defer layout.release();
    const frame = try take(layout.render(run));
    defer frame.release();
    const d = doc.memory();
    const l = layout.memory();
    const f = frame.memory();
    const memory = core.Memory{
        .peak = @max(d.peak, d.retained + l.peak, d.retained + l.retained + f.peak),
        .retained = f.retained,
    };
    return sampleCase(io, name, once, .{ source, columns }, memory);
}

fn sampleCase(io: std.Io, name: Str, comptime operation: anytype, args: anytype, memory: ?core.Memory) !void {
    const width = try @call(.auto, operation, args);
    var samples: [9]u64 = undefined;
    for (&samples) |*sample| {
        const start = std.Io.Clock.awake.now(io);
        var runs: u64 = 0;
        while (true) {
            if (try @call(.auto, operation, args) != width) return error.InconsistentWidth;
            runs += 1;
            const elapsed = start.durationTo(std.Io.Clock.awake.now(io)).toNanoseconds();
            if (elapsed >= 8 * std.time.ns_per_ms) {
                sample.* = @as(u64, @intCast(elapsed)) / runs;
                break;
            }
        }
    }
    std.mem.sort(u64, &samples, {}, std.sort.asc(u64));
    const median = samples[samples.len / 2];
    var buf: [176]u8 = undefined;
    const line = if (memory) |m|
        try std.fmt.bufPrint(&buf, "{s},{d},{d},{d},{d}\n", .{ name, width, median, m.peak, m.retained })
    else
        try std.fmt.bufPrint(&buf, "{s},{d},{d},,\n", .{ name, width, median });
    try std.Io.File.stdout().writeStreamingAll(io, line);
}

const run = core.Run{ .allocator = std.heap.c_allocator };

fn take(result: anytype) !@TypeOf(result.ok) {
    return switch (result) {
        .ok => |item| item,
        .err => |failure| {
            std.debug.print("benchmark failed: {any}\n", .{failure});
            return error.RenderFailed;
        },
    };
}

fn parse(source: Str) !usize {
    const doc = try take(core.parse(run, source));
    defer doc.release();
    std.mem.doNotOptimizeAway(doc.elements());
    return doc.elements().len;
}

fn place(doc: *core.Diagram, view: core.Viewport) !usize {
    const layout = try take(doc.layout(run, view));
    defer layout.release();
    return layout.size().width;
}

fn paint(layout: *core.Layout) !usize {
    const frame = try take(layout.render(run));
    defer frame.release();
    std.mem.doNotOptimizeAway(frame.lines());
    return frame.size().width;
}

// Both paths produce independent frames. The second keeps just the parsed
// diagram across viewport changes, not any of the measured layouts.
fn resize(source: Str, parsed: ?*core.Diagram) !usize {
    var width: usize = 0;
    for ([_]usize{ 120, 40, 80, 120 }) |columns| {
        const view = core.Viewport{ .columns = columns };
        const frame = try take(if (parsed) |doc| doc.render(run, view) else core.render(run, source, view));
        defer frame.release();
        std.mem.doNotOptimizeAway(frame.lines());
        width = frame.size().width;
    }
    return width;
}

pub fn main(init: std.process.Init) !void {
    try std.Io.File.stdout().writeStreamingAll(init.io, "case,width_or_elements,median_ns,peak_bytes,retained_bytes\n");
    inline for (.{ "request", "branch", "sequence", "pie", "state-cross-mixed", "class-complex-topology", "er-network", "mindmap", "timeline", "gitgraph", "flow-subgraph-mixed-nested", "flow-multi-4x4" }) |name| {
        try measure(init.io, name, @embedFile("fixtures/" ++ name ++ ".mmd"), null);
    }
    inline for (.{ "LR", "RL", "TD", "BT" }) |dir| {
        try measure(init.io, "dense-" ++ dir, "flowchart " ++ dir ++ "\nA & B & C & D & E & F & G & H --> S & T & U & V & W & X & Y & Z", null);
    }
    const sources = "A0 & A1 & A2 & A3 & A4 & A5 & A6 & A7";
    const targets = "B0 & B1 & B2 & B3 & B4 & B5 & B6 & B7";
    const dense = "flowchart LR\nsubgraph Producer\n" ++ sources ++ "\nend\nsubgraph Consumer\n" ++ targets ++ "\nend\n" ++ sources ++ " --> " ++ targets;
    try measure(init.io, "scoped-dense", dense, null);
    try measure(init.io, "scoped-dense-80", dense, 80);
    const chains = comptime blk: {
        var left: Str = "";
        var right: Str = "";
        var links: Str = "";
        for (0..16) |i| {
            const id = std.fmt.comptimePrint("{d}", .{i});
            left = left ++ "A" ++ id ++ " --> X" ++ id ++ "\n";
            right = right ++ "B" ++ id ++ " --> Y" ++ id ++ "\n";
            links = links ++ "X" ++ id ++ " --> B" ++ id ++ "\n";
        }
        break :blk "flowchart LR\nsubgraph Producers\ndirection TD\n" ++ left ++ "end\nsubgraph Consumers\ndirection TD\n" ++ right ++ "end\n" ++ links;
    };
    try measure(init.io, "mixed-chains-16", chains, 80);
    inline for (.{ "sequence", "eval/class-compiler-ir" }) |name| {
        const source = @embedFile("fixtures/" ++ name ++ ".mmd");
        const doc = try take(core.parse(run, source));
        defer doc.release();
        const view = core.Viewport{ .columns = 40 };
        const layout = try take(doc.layout(run, view));
        defer layout.release();
        const frame = try take(layout.render(run));
        defer frame.release();
        try sampleCase(init.io, name ++ "-parse", parse, .{source}, doc.memory());
        try sampleCase(init.io, name ++ "-layout-40", place, .{ doc, view }, layout.memory());
        try sampleCase(init.io, name ++ "-paint-40", paint, .{layout}, frame.memory());
        try sampleCase(init.io, name ++ "-resize-reparse", resize, .{ source, null }, null);
        try sampleCase(init.io, name ++ "-resize-reuse", resize, .{ source, doc }, null);
    }
}
