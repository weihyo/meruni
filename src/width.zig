const std = @import("std");
const Str = []const u8;
const data = @embedFile("unicode/ucd.bin");

const Break = enum(u4) { other, cr, lf, control, extend, zwj, regional, prepend, spacing, l, v, t, lv, lvt };
const Prop = packed struct(u16) {
    kind: Break,
    indic: enum(u2) { none, consonant, linker, extend },
    pict: bool,
    wide: bool,
    zero: bool,
    pad: u7,
};
fn read(i: usize) usize {
    return std.mem.readInt(u16, data[i..][0..2], .little);
}
fn properties(cp: u21) Prop {
    const page = read((cp >> 7) * 2);
    return @bitCast(@as(u16, @intCast(read(0x4400 + page * 256 + @as(usize, cp % 128) * 2))));
}
pub fn forbidden(cp: u21) bool {
    return switch (cp) {
        0...31, 127...159, 0x61c, 0x200e, 0x200f, 0x2028...0x202e, 0x2066...0x2069 => true,
        else => false,
    };
}
pub fn validate(s: Str) !void {
    // Printable ASCII and Mermaid whitespace need no UTF-8 decoding.
    for (s) |byte| {
        if (byte >= 128) break;
        if ((byte < 32 or byte == 127) and byte != '\n' and byte != '\r' and byte != '\t') return error.UnsupportedWidth;
    } else return;
    var it = (std.unicode.Utf8View.init(s) catch return error.UnsupportedWidth).iterator();
    while (it.nextCodepoint()) |cp| if (forbidden(cp) and cp != '\n' and cp != '\r' and cp != '\t') return error.UnsupportedWidth;
}
const Boundary = struct {
    prev: Break = .other,
    odd: bool = false,
    pict: bool = false,
    joined: bool = false,
    indic: enum { none, consonant, linked } = .none,

    // UAX #29 extended grapheme boundaries, GB3–GB999.
    fn joins(s: Boundary, p: Prop) bool {
        const a = s.prev;
        const b = p.kind;
        if (a == .cr and b == .lf) return true;
        if (control(a) or control(b)) return false;
        if (a == .l and (b == .l or b == .v or b == .lv or b == .lvt)) return true;
        if ((a == .lv or a == .v) and (b == .v or b == .t)) return true;
        if ((a == .lvt or a == .t) and b == .t) return true;
        if (b == .extend or b == .zwj or b == .spacing or a == .prepend) return true;
        return (s.indic == .linked and p.indic == .consonant) or (s.joined and p.pict) or (s.odd and b == .regional);
    }
    fn control(k: Break) bool {
        return k == .cr or k == .lf or k == .control;
    }
    fn push(s: *Boundary, p: Prop) void {
        s.prev = p.kind;
        s.odd = p.kind == .regional and !s.odd;
        s.joined = s.pict and p.kind == .zwj;
        s.pict = p.pict or (s.pict and p.kind == .extend);
        switch (p.indic) {
            .none => s.indic = .none,
            .consonant => s.indic = .consonant,
            .linker => if (s.indic != .none) {
                s.indic = .linked;
            },
            .extend => {},
        }
    }
};
pub const Cluster = struct { bytes: Str, cells: usize };
// The public render boundary validates UTF-8 before any slicing.
pub fn next(s: *Str) ?Cluster {
    if (s.len == 0) return null;
    if (s.*[0] >= 32 and s.*[0] < 127 and (s.len == 1 or s.*[1] < 128)) {
        const a = s.*[0..1];
        s.* = s.*[1..];
        return .{ .bytes = a, .cells = 1 };
    }
    var state = Boundary{};
    var n: usize = 0;
    var cells: usize = 0;
    var it = std.unicode.Utf8View.initUnchecked(s.*).iterator();
    while (it.nextCodepoint()) |cp| {
        const p = properties(cp);
        if (n > 0 and !state.joins(p)) break;
        if (!p.zero) cells = @max(cells, if (p.wide) @as(usize, 2) else 1);
        if ((cp == 0xfe0f and cells != 0) or (state.odd and p.kind == .regional)) cells = 2;
        state.push(p);
        n = it.i;
    }
    const bytes = s.*[0..n];
    s.* = s.*[n..];
    return .{ .bytes = bytes, .cells = cells };
}
pub fn width(input: Str) usize {
    // Fall back on the whole string: an ASCII base can be part of the
    // following non-ASCII cluster (e.g. a keycap or a variation selector).
    for (input) |b| {
        if (b < 32 or b >= 127) break;
    } else return input.len;
    var s = input;
    var sum: usize = 0;
    while (next(&s)) |c| sum += c.cells;
    return sum;
}
