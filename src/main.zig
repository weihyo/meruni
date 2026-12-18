const std = @import("std");
const build_options = @import("build_options");
const lib = @import("meruni");
const Str = []const u8;

const usage =
    \\Usage: meruni [OPTIONS] [FILE]
    \\
    \\Render a Mermaid diagram as Unicode terminal graphics.
    \\Reads from FILE when provided (or stdin when omitted or '-').
    \\
    \\Options:
    \\  --columns <N>           Maximum output width in terminal columns
    \\  --rows <N>              Maximum output height in terminal rows
    \\  --max-input-bytes <N>   Override input byte budget
    \\  --max-cells <N>         Override canvas cell budget
    \\  --ansi[=truecolor]      Emit ANSI SGR output (16-color, or 24-bit with =truecolor)
    \\  --color <MODE>          Color mode: never (default), auto, always, truecolor
    \\  --json                  Emit protocol v2 JSON instead of plain text
    \\  -V, --version           Show version and exit
    \\  -h, --help              Show this help and exit
    \\
;

const ColorMode = enum {
    never,
    auto,
    always,
    truecolor,

    fn parse(raw: Str) !ColorMode {
        if (std.mem.eql(u8, raw, "never")) return .never;
        if (std.mem.eql(u8, raw, "auto")) return .auto;
        if (std.mem.eql(u8, raw, "always")) return .always;
        if (std.mem.eql(u8, raw, "truecolor")) return .truecolor;
        return error.Color;
    }
};

fn writeLine(io: std.Io, file: std.Io.File, bytes: Str) !void {
    try file.writeStreamingAll(io, bytes);
    try file.writeStreamingAll(io, "\n");
}

fn readBounded(a: std.mem.Allocator, io: std.Io, file: std.Io.File, max_bytes: usize) !Str {
    var buf: std.ArrayList(u8) = .empty;
    var io_buf: [4096]u8 = undefined;
    var reader = file.readerStreaming(io, &io_buf);
    reader.interface.appendRemaining(a, &buf, .limited(max_bytes)) catch |err| switch (err) {
        error.StreamTooLong => return buf.items,
        else => return err,
    };
    return buf.items;
}

fn readInput(a: std.mem.Allocator, io: std.Io, path: ?Str, max_input_bytes: usize) !Str {
    const limit = max_input_bytes +| 1;
    if (path) |p| {
        if (!std.mem.eql(u8, p, "-")) {
            const file = try std.Io.Dir.cwd().openFile(io, p, .{});
            defer file.close(io);
            return readBounded(a, io, file, limit);
        }
    }
    return readBounded(a, io, std.Io.File.stdin(), limit);
}

// Spans are compact tuples on the wire and in both dynamic hosts. The
// typed Zig and C APIs retain named fields.
const JsonFrame = struct {
    view: lib.Frame.View,

    pub fn jsonStringify(self: JsonFrame, j: *std.json.Stringify) !void {
        try j.beginObject();
        inline for (@typeInfo(lib.Frame.View).@"struct".field_names) |key| {
            try j.objectField(key);
            if (comptime std.mem.eql(u8, key, "lines")) {
                try j.beginArray();
                for (self.view.lines) |line| {
                    try j.beginObject();
                    try j.objectField("text");
                    try j.write(line.text);
                    try j.objectField("spans");
                    try j.beginArray();
                    for (line.spans) |span| {
                        try j.beginArray();
                        try j.write(span.start);
                        try j.write(span.end);
                        try j.write(span.role);
                        if (span.style) |style| try j.write(style);
                        try j.endArray();
                    }
                    try j.endArray();
                    try j.endObject();
                }
                try j.endArray();
            } else try j.write(@field(self.view, key));
        }
        try j.endObject();
    }
};

fn run(init: std.process.Init) !u8 {
    const a = init.arena.allocator();
    const io = init.io;
    var args = try init.minimal.args.iterateAllocator(a);
    _ = args.next();

    var json = false;
    var color: ColorMode = .never;
    var options = lib.Run{ .allocator = std.heap.page_allocator };
    var view = lib.Viewport{};
    var input_path: ?Str = null;
    var positional_only = false;

    while (args.next()) |s| {
        if (!positional_only and std.mem.eql(u8, s, "--")) {
            positional_only = true;
        } else if (!positional_only and (std.mem.eql(u8, s, "-h") or std.mem.eql(u8, s, "--help"))) {
            try std.Io.File.stdout().writeStreamingAll(io, usage);
            return 0;
        } else if (!positional_only and (std.mem.eql(u8, s, "-V") or std.mem.eql(u8, s, "--version"))) {
            try writeLine(io, std.Io.File.stdout(), "meruni " ++ build_options.version);
            return 0;
        } else if (!positional_only and std.mem.eql(u8, s, "--json")) {
            json = true;
        } else if (!positional_only and std.mem.eql(u8, s, "--ansi")) {
            color = .always;
        } else if (!positional_only and std.mem.eql(u8, s, "--ansi=truecolor")) {
            color = .truecolor;
        } else if (!positional_only and std.mem.eql(u8, s, "--color")) {
            const raw = args.next() orelse return error.Color;
            color = try ColorMode.parse(raw);
        } else if (!positional_only and std.mem.startsWith(u8, s, "--color=")) {
            color = try ColorMode.parse(s["--color=".len..]);
        } else if (!positional_only and std.mem.eql(u8, s, "--columns")) {
            const raw = args.next() orelse return error.Columns;
            view.columns = std.fmt.parseInt(usize, raw, 10) catch return error.Columns;
        } else if (!positional_only and std.mem.startsWith(u8, s, "--columns=")) {
            view.columns = std.fmt.parseInt(usize, s["--columns=".len..], 10) catch return error.Columns;
        } else if (!positional_only and std.mem.eql(u8, s, "--rows")) {
            const raw = args.next() orelse return error.Rows;
            view.rows = std.fmt.parseInt(usize, raw, 10) catch return error.Rows;
        } else if (!positional_only and std.mem.startsWith(u8, s, "--rows=")) {
            view.rows = std.fmt.parseInt(usize, s["--rows=".len..], 10) catch return error.Rows;
        } else if (!positional_only and std.mem.eql(u8, s, "--max-input-bytes")) {
            const raw = args.next() orelse return error.LimitArg;
            options.limits.max_input_bytes = std.fmt.parseInt(usize, raw, 10) catch return error.LimitArg;
        } else if (!positional_only and std.mem.startsWith(u8, s, "--max-input-bytes=")) {
            options.limits.max_input_bytes = std.fmt.parseInt(usize, s["--max-input-bytes=".len..], 10) catch return error.LimitArg;
        } else if (!positional_only and std.mem.eql(u8, s, "--max-cells")) {
            const raw = args.next() orelse return error.LimitArg;
            options.limits.max_cells = std.fmt.parseInt(usize, raw, 10) catch return error.LimitArg;
        } else if (!positional_only and std.mem.startsWith(u8, s, "--max-cells=")) {
            options.limits.max_cells = std.fmt.parseInt(usize, s["--max-cells=".len..], 10) catch return error.LimitArg;
        } else if (!positional_only and s.len > 1 and s[0] == '-') {
            return error.Usage;
        } else if (input_path == null) {
            input_path = s;
        } else {
            return error.Usage;
        }
    }
    if (json and (color == .always or color == .truecolor)) return error.Usage;

    const stdout = std.Io.File.stdout();
    const stderr = std.Io.File.stderr();
    const source = readInput(a, io, input_path, options.limits.max_input_bytes) catch |err| {
        if (input_path) |p| if (!std.mem.eql(u8, p, "-")) {
            try writeLine(io, stderr, try std.fmt.allocPrint(a, "meruni: {s}: {s}", .{ p, @errorName(err) }));
            return 2;
        };
        return err;
    };
    const version: u8 = 2;
    const result = switch (lib.render(options, source, view)) {
        .ok => |frame| frame,
        .err => |failure| {
            const f = failure.info();
            if (json) {
                try writeLine(io, stdout, try std.json.Stringify.valueAlloc(a, .{ .protocol_version = version, .@"error" = f }, .{ .emit_null_optional_fields = false }));
            } else {
                try writeLine(io, stderr, try std.fmt.allocPrint(a, "{s}: {s}", .{ f.code, f.message }));
            }
            return 2;
        },
    };
    defer result.release();
    if (json) {
        try writeLine(io, stdout, try std.json.Stringify.valueAlloc(a, .{ .protocol_version = version, .frame = JsonFrame{ .view = result.view() } }, .{ .emit_null_optional_fields = false }));
    } else {
        const emit_ansi = switch (color) {
            .never => false,
            .always, .truecolor => true,
            .auto => blk: {
                const no_color = init.environ_map.get("NO_COLOR");
                if (no_color != null and no_color.?.len > 0) break :blk false;
                if (init.environ_map.get("TERM")) |term| if (std.mem.eql(u8, term, "dumb")) break :blk false;
                break :blk stdout.isTty(io) catch false;
            },
        };
        if (emit_ansi) {
            const palette: lib.ansi.Palette = if (color == .truecolor) .truecolor else .standard;
            try writeLine(io, stdout, try lib.ansi.format(a, result, .{ .palette = palette }));
        } else {
            for (result.lines()) |line| try writeLine(io, stdout, line.text);
        }
        for (result.diagnostics()) |notice| {
            const message = if (notice.range) |range|
                try std.fmt.allocPrint(a, "line {d}: {s}", .{ std.mem.count(u8, source[0..range.start], "\n") + 1, notice.message })
            else
                notice.message;
            try writeLine(io, stderr, message);
        }
    }
    return 0;
}

pub fn main(init: std.process.Init) u8 {
    return run(init) catch |err| {
        const io = init.io;
        const msg = switch (err) {
            error.Usage => "meruni: invalid arguments (try --help)\n",
            error.Rows => "meruni: --rows requires a nonnegative integer\n",
            error.Columns => "meruni: --columns requires a nonnegative integer\n",
            error.LimitArg => "meruni: limit option requires a nonnegative integer\n",
            error.Color => "meruni: --color must be never, auto, always, or truecolor\n",
            else => null,
        };
        if (msg) |m| {
            std.Io.File.stderr().writeStreamingAll(io, m) catch {};
        } else {
            var buf: [128]u8 = undefined;
            const formatted = std.fmt.bufPrint(&buf, "meruni: {s}\n", .{@errorName(err)}) catch "meruni: error\n";
            std.Io.File.stderr().writeStreamingAll(io, formatted) catch {};
        }
        return 2;
    };
}
