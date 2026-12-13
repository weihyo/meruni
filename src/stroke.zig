//! Connection symbols stay distinct from text, even when a label contains
//! the same Unicode characters as an elbow or a crossing.

const Str = []const u8;
const base = 0x2500;

// U+2500..U+257F is a compact alphabet. Its index encodes the pen and
// connectivity; emit UTF-8 only when materializing a row.
pub const Stroke = enum(u8) {
    horizontal = '─' - base,
    vertical = '│' - base,
    dash_x = '╌' - base,
    dash_y = '╎' - base,
    heavy_x = '━' - base,
    heavy_y = '┃' - base,
    active = '║' - base,
    east_south = '┌' - base,
    south_west = '┐' - base,
    east_north = '└' - base,
    north_west = '┘' - base,
    heavy_es = '┏' - base,
    heavy_sw = '┓' - base,
    heavy_en = '┗' - base,
    heavy_nw = '┛' - base,
    east = '├' - base,
    west = '┤' - base,
    south = '┬' - base,
    north = '┴' - base,
    junction = '┼' - base,
    crossing = '╪' - base,
    active_crossing = '╫' - base,
    round_sw = '╮' - base,
    round_nw = '╯' - base,
    under_label = 253,
    legend = 254,
    literal = 255,
    _,

    const glyphs = blk: {
        var all: [128][3]u8 = undefined;
        for (&all, 0..) |*g, i| g.* = .{ 0xe2, @intCast(0x94 + i / 64), @intCast(0x80 + i % 64) };
        break :blk all;
    };

    pub fn glyph(stroke: Stroke) Str {
        return &glyphs[@backingInt(stroke)];
    }

    pub fn of(s: Str) Stroke {
        if (s.len != 3 or s[0] != 0xe2 or (s[1] & 0xfe) != 0x94) return .literal;
        return @fromBackingInt(@intCast(((s[1] & 1) << 6) | (s[2] & 63)));
    }

    pub fn flipY(s: Stroke) Stroke {
        return switch (s) {
            .east_south => .east_north,
            .east_north => .east_south,
            .south_west => .north_west,
            .north_west => .south_west,
            .south => .north,
            .north => .south,
            else => s,
        };
    }

    pub fn hasBytes(s: Stroke) bool {
        return @backingInt(s) >= @backingInt(Stroke.under_label);
    }

    // E, S, W, N. Tee ports on a box only carry a wire normal to the
    // border; the other two arms belong to the frame.
    pub fn arms(s: Stroke, border: bool) u4 {
        return switch (s) {
            .horizontal, .dash_x, .heavy_x, .under_label => 5,
            .vertical, .dash_y, .heavy_y, .active => 10,
            .east_south, .heavy_es => 3,
            .south_west, .heavy_sw, .round_sw => 6,
            .east_north, .heavy_en => 9,
            .north_west, .heavy_nw, .round_nw => 12,
            .east => if (border) 1 else 11,
            .south => if (border) 2 else 7,
            .west => if (border) 4 else 14,
            .north => if (border) 8 else 13,
            .legend => 0,
            else => 15,
        };
    }

    pub fn isHorizontal(s: Stroke) bool {
        return s == .horizontal or s == .heavy_x or s == .dash_x;
    }

    pub fn isVertical(s: Stroke) bool {
        return s == .vertical or s == .heavy_y or s == .dash_y;
    }

    pub fn isCrossing(s: Stroke) bool {
        return s == .crossing or s == .active_crossing;
    }

    pub fn isBend(s: Stroke) bool {
        return switch (s) {
            .east_south, .south_west, .east_north, .north_west, .heavy_es, .heavy_sw, .heavy_en, .heavy_nw => true,
            else => false,
        };
    }
};
