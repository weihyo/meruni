//! Safe ANSI SGR rendering over structured Meruni spans and style definitions.
//! Never interpolates untrusted user bytes into escape sequences.
const std = @import("std");
const c = @import("common.zig");
const Str = c.Str;
const Frame = @import("core.zig").Frame;

pub const Palette = enum {
    /// Standard 16-color SGR codes that adapt to light and dark terminal themes.
    standard,
    /// Fixed 24-bit palette matching preview.html for dark terminals.
    truecolor,
};

pub const Options = struct {
    palette: Palette = .standard,
    /// Apply validated hex (`#rgb`, `#rrggbb`) and named `stroke` and `color` rules from the frame.
    use_class_colors: bool = true,
};

pub const Rgb = [3]u8;

fn hexNibble(ch: u8) ?u8 {
    return switch (ch) {
        '0'...'9' => ch - '0',
        'a'...'f' => ch - 'a' + 10,
        'A'...'F' => ch - 'A' + 10,
        else => null,
    };
}

pub fn parseHexRgb(raw: Str) ?Rgb {
    const s = c.trim(raw);
    if (s.len == 4 and s[0] == '#') {
        const r = hexNibble(s[1]) orelse return null;
        const g = hexNibble(s[2]) orelse return null;
        const b = hexNibble(s[3]) orelse return null;
        return .{ r * 17, g * 17, b * 17 };
    }
    if (s.len == 7 and s[0] == '#') {
        const r1 = hexNibble(s[1]) orelse return null;
        const r2 = hexNibble(s[2]) orelse return null;
        const g1 = hexNibble(s[3]) orelse return null;
        const g2 = hexNibble(s[4]) orelse return null;
        const b1 = hexNibble(s[5]) orelse return null;
        const b2 = hexNibble(s[6]) orelse return null;
        return .{ r1 * 16 + r2, g1 * 16 + g2, b1 * 16 + b2 };
    }
    return null;
}

const named_colors = [_]struct { name: Str, rgb: Rgb }{
    .{ .name = "red", .rgb = .{ 220, 38, 38 } },
    .{ .name = "green", .rgb = .{ 22, 163, 74 } },
    .{ .name = "blue", .rgb = .{ 37, 99, 235 } },
    .{ .name = "yellow", .rgb = .{ 234, 179, 8 } },
    .{ .name = "cyan", .rgb = .{ 6, 182, 212 } },
    .{ .name = "magenta", .rgb = .{ 217, 70, 239 } },
    .{ .name = "orange", .rgb = .{ 234, 88, 12 } },
    .{ .name = "purple", .rgb = .{ 147, 51, 234 } },
    .{ .name = "pink", .rgb = .{ 236, 72, 153 } },
    .{ .name = "teal", .rgb = .{ 13, 148, 136 } },
    .{ .name = "navy", .rgb = .{ 30, 58, 138 } },
    .{ .name = "maroon", .rgb = .{ 153, 27, 27 } },
    .{ .name = "gray", .rgb = .{ 107, 114, 128 } },
    .{ .name = "grey", .rgb = .{ 107, 114, 128 } },
    .{ .name = "white", .rgb = .{ 243, 246, 250 } },
    .{ .name = "black", .rgb = .{ 17, 24, 39 } },
};

pub fn parseColor(raw: Str) ?Rgb {
    if (parseHexRgb(raw)) |rgb| return rgb;
    const s = c.trim(raw);
    for (named_colors) |entry| if (c.ieq(s, entry.name)) return entry.rgb;
    return null;
}

const StyleCode = union(enum) {
    none,
    static: Str,
    rgb: struct { bold: bool, color: Rgb },

    fn eql(a: StyleCode, b: StyleCode) bool {
        return switch (a) {
            .none => b == .none,
            .static => |sa| b == .static and c.eq(sa, b.static),
            .rgb => |ra| b == .rgb and ra.bold == b.rgb.bold and std.mem.eql(u8, &ra.color, &b.rgb.color),
        };
    }

    fn emit(self: StyleCode, a: c.Alloc, out: *c.List(u8)) !void {
        switch (self) {
            .none => try out.appendSlice(a, "\x1b[0m"),
            .static => |seq| try out.appendSlice(a, seq),
            .rgb => |v| {
                var buf: [32]u8 = undefined;
                const seq = if (v.bold)
                    std.fmt.bufPrint(&buf, "\x1b[1;38;2;{d};{d};{d}m", .{ v.color[0], v.color[1], v.color[2] }) catch unreachable
                else
                    std.fmt.bufPrint(&buf, "\x1b[38;2;{d};{d};{d}m", .{ v.color[0], v.color[1], v.color[2] }) catch unreachable;
                try out.appendSlice(a, seq);
            },
        }
    }
};

fn roleStyle(role: c.Role, palette: Palette) StyleCode {
    return switch (palette) {
        .standard => if (role == .border)
            .{ .static = "\x1b[34m" }
        else if (role == .edge)
            .{ .static = "\x1b[36m" }
        else if (role == .edgeLabel)
            .{ .static = "\x1b[33m" }
        else if (role == .title)
            .{ .static = "\x1b[1m" }
        else
            .none,
        .truecolor => if (role == .border)
            .{ .rgb = .{ .bold = false, .color = .{ 144, 169, 201 } } }
        else if (role == .edge)
            .{ .rgb = .{ .bold = false, .color = .{ 115, 219, 186 } } }
        else if (role == .edgeLabel)
            .{ .rgb = .{ .bold = false, .color = .{ 255, 203, 130 } } }
        else if (role == .title)
            .{ .rgb = .{ .bold = true, .color = .{ 243, 246, 250 } } }
        else if (role == .text)
            .{ .rgb = .{ .bold = false, .color = .{ 243, 246, 250 } } }
        else
            .none,
    };
}

fn classRgb(result: *Frame, classes: []const Str, role: c.Role) ?Rgb {
    const defs = result.definitions();
    const prop_name: Str = if (role == .border or role == .edge)
        "stroke"
    else if (role == .text or role == .edgeLabel or role == .title)
        "color"
    else
        return null;
    var chosen: ?Rgb = null;
    for (classes) |cls_name| {
        for (defs) |entry| {
            if (!c.eq(entry.name, cls_name)) continue;
            for (entry.properties) |kv| {
                if (!c.eq(kv[0], prop_name)) continue;
                if (parseColor(kv[1])) |rgb| chosen = rgb;
            }
        }
    }
    return chosen;
}

/// Format a rendered diagram as ANSI-colored lines separated by `\n`.
/// Stripping all SGR sequences (`ESC[...m`) reproduces `result.lines` verbatim.
pub fn format(a: c.Alloc, result: *Frame, options: Options) !Str {
    var out: c.List(u8) = .empty;
    errdefer out.deinit(a);
    for (result.lines(), 0..) |row, y| {
        if (y > 0) try out.append(a, '\n');
        var active: StyleCode = .none;
        for (row.spans) |span| {
            const text = row.text[span.start..span.end];
            var wanted = roleStyle(span.role, options.palette);
            if (options.use_class_colors) if (span.style) |i| {
                if (classRgb(result, result.styles()[i].classes, span.role)) |rgb| {
                    wanted = .{ .rgb = .{ .bold = span.role == .title, .color = rgb } };
                }
            };
            if (!active.eql(wanted)) {
                if (active != .none and wanted != .none) try out.appendSlice(a, "\x1b[0m");
                try wanted.emit(a, &out);
                active = wanted;
            }
            try out.appendSlice(a, text);
        }
        if (active != .none) try out.appendSlice(a, "\x1b[0m");
    }
    return out.toOwnedSlice(a);
}
