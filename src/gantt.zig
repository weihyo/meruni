const std = @import("std");
const c = @import("common.zig");
const Str = c.Str;
const Grid = c.Grid;
const Ctx = c.Ctx;
const width = c.width;
const trim = c.trim;
const eq = c.eq;
const starts = c.starts;
const bad = c.bad;

const Status = enum { normal, done, active, crit, milestone };

const Entry = union(enum) {
    section: struct { element: c.Id, name: Str },
    task: usize,
};

const Task = struct {
    element: c.Id = .none,
    name: Str,

    id: Str = "",
    status: Status = .normal,
    start: i64 = 0,
    end: i64 = 0,
    dur_label: Str = "",
};

fn isLeap(year: i64) bool {
    return (@mod(year, 4) == 0 and @mod(year, 100) != 0) or @mod(year, 400) == 0;
}

fn daysInMonth(year: i64, month: u8) u8 {
    return switch (month) {
        1, 3, 5, 7, 8, 10, 12 => 31,
        4, 6, 9, 11 => 30,
        2 => if (isLeap(year)) 29 else 28,
        else => 0,
    };
}

/// Convert civil YYYY-MM-DD to days since 1970-01-01 (Howard Hinnant's algorithm).
fn civilToDays(year: i64, month: u8, day: u8) i64 {
    const y = year - @as(i64, @intFromBool(month <= 2));
    const era = @divFloor(y, 400);
    const yoe: u64 = @intCast(y - era * 400);
    const m: u64 = month;
    const d: u64 = day;
    const doy = (153 * (if (m > 2) m - 3 else m + 9) + 2) / 5 + d - 1;
    const doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + @as(i64, @intCast(doe)) - 719468;
}

fn daysToCivil(z_in: i64) struct { year: i64, month: u8, day: u8 } {
    const z = z_in + 719468;
    const era = @divFloor(z, 146097);
    const doe: u64 = @intCast(z - era * 146097);
    const yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    const y = @as(i64, @intCast(yoe)) + era * 400;
    const doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    const mp = (5 * doy + 2) / 153;
    const d: u8 = @intCast(doy - (153 * mp + 2) / 5 + 1);
    const m: u8 = @intCast(if (mp < 10) mp + 3 else mp - 9);
    return .{ .year = y + @as(i64, @intFromBool(m <= 2)), .month = m, .day = d };
}

fn parseDate(raw: Str) ?i64 {
    const s = trim(raw);
    if (s.len < 10) return null;
    const date_part = s[0..10];
    const sep = date_part[4];
    if ((sep != '-' and sep != '/') or date_part[7] != sep) return null;
    // Allow optional HH:mm suffix after space/T.
    if (s.len > 10 and s[10] != ' ' and s[10] != 'T') return null;
    const year = std.fmt.parseInt(i64, date_part[0..4], 10) catch return null;
    const month = std.fmt.parseInt(u8, date_part[5..7], 10) catch return null;
    const day = std.fmt.parseInt(u8, date_part[8..10], 10) catch return null;
    if (year < 1 or year > 9999 or month < 1 or month > 12) return null;
    const dim = daysInMonth(year, month);
    if (day < 1 or day > dim) return null;
    return civilToDays(year, month, day);
}

fn parseDurationDays(raw: Str) ?i64 {
    const s = trim(raw);
    if (s.len < 2) return null;
    const unit = std.ascii.toLower(s[s.len - 1]);
    const n = std.fmt.parseInt(i64, s[0 .. s.len - 1], 10) catch return null;
    if (n < 0 or n > 36500) return null;
    return switch (unit) {
        'd' => n,
        'w' => n * 7,
        'h' => if (n == 0) 0 else @divTrunc(n + 23, 24),
        'm' => if (n == 0) 0 else @divTrunc(n + 1439, 1440),
        else => null,
    };
}

fn formatDate(a: c.Alloc, day: i64) !Str {
    const d = daysToCivil(day);
    return c.fmt(a, "{d:0>4}-{d:0>2}-{d:0>2}", .{ @as(u32, @intCast(d.year)), d.month, d.day });
}

fn formatDuration(a: c.Alloc, days: i64, milestone: bool) !Str {
    if (milestone or days == 0) return "0d";
    return c.fmt(a, "{d}d", .{days});
}

pub const Model = struct { title: c.Heading, tasks: []const Task, entries: []const Entry };

pub fn parse(ctx: *c.Parser, lines: []const Str) c.Err!Model {
    const a = ctx.a;
    var title = c.Heading{};
    var tasks: c.List(Task) = .empty;
    var entries: c.List(Entry) = .empty;
    var last_end: ?i64 = null;
    var section: Str = "";

    for (lines) |s| {
        try ctx.locate(s);
        if (starts(s, "accTitle:") or starts(s, "accDescr:")) {
            try ctx.accessHeading(s);
            continue;
        }
        const kind, const rest = c.word(s);
        if (c.ieq(kind, "title")) {
            if (rest.len == 0) return bad;
            try title.set(ctx, rest);
            continue;
        }
        if (c.ieq(kind, "section")) {
            if (rest.len == 0) return bad;
            const sec = try c.label(a, rest);
            if (sec.len == 0) return bad;
            section = sec;
            try entries.append(a, .{ .section = .{ .element = try ctx.index.add(.group, sec, s), .name = sec } });
            continue;
        }
        if (c.oneOf(kind, "dateFormat axisFormat tickInterval excludes includes todayMarker weekday")) {
            if (rest.len == 0) return bad;
            continue;
        }

        const colon = c.outside(s, ":") orelse return bad;
        const name = try c.label(a, s[0..colon]);
        const spec = trim(s[colon + 1 ..]);
        if (name.len == 0 or spec.len == 0) return bad;
        if (tasks.items.len >= ctx.limits.max_gantt_tasks) return error.LimitGanttTasks;

        var tokens: c.List(Str) = .empty;
        var it = std.mem.splitScalar(u8, spec, ',');
        while (it.next()) |raw_tok| {
            const tok = trim(raw_tok);
            if (tok.len == 0) return bad;
            try tokens.append(a, tok);
        }
        if (tokens.items.len == 0) return bad;

        var task = Task{ .name = name };
        var idx: usize = 0;
        while (idx < tokens.items.len) : (idx += 1) {
            const tok = tokens.items[idx];
            if (c.ieq(tok, "milestone") or c.ieq(tok, "vert")) {
                task.status = .milestone;
            } else if (c.ieq(tok, "crit")) {
                if (task.status != .milestone) task.status = .crit;
            } else if (c.ieq(tok, "done")) {
                if (task.status == .normal) task.status = .done;
            } else if (c.ieq(tok, "active")) {
                if (task.status == .normal) task.status = .active;
            } else break;
        }
        const rem = tokens.items[idx..];
        if (rem.len == 0 or rem.len > 3) return bad;

        var pos: usize = 0;
        // Optional task ID precedes start/end when 2-3 tokens remain and the first
        // token is neither a date, duration, nor `after ...`.
        const first = rem[0];
        const first_is_after = c.ieq(c.word(first)[0], "after");
        const first_is_date = parseDate(first) != null;
        const first_is_dur = parseDurationDays(first) != null;
        if (!first_is_after and !first_is_date and !first_is_dur) {
            if (!c.id(first)) return bad;
            for (tasks.items) |prior| if (eq(prior.id, first)) return bad;
            task.id = first;
            pos = 1;
        }
        const time_parts = rem[pos..];
        if (time_parts.len == 0 or time_parts.len > 2) return bad;

        var start_day: i64 = undefined;
        var end_day: i64 = undefined;
        if (time_parts.len == 1) {
            if (parseDate(time_parts[0])) |d| {
                start_day = d;
                end_day = if (task.status == .milestone) d else d + 1;
            } else if (parseDurationDays(time_parts[0])) |dur| {
                start_day = last_end orelse return bad;
                end_day = start_day + dur;
            } else return bad;
        } else {
            // Explicit start (date or `after id...`) + end (date or duration).
            const p0 = time_parts[0];
            const w0, const w0_rest = c.word(p0);
            if (c.ieq(w0, "after")) {
                if (w0_rest.len == 0) return bad;
                var dep_end: ?i64 = null;
                var deps = std.mem.tokenizeAny(u8, w0_rest, " \t");
                while (deps.next()) |dep_id| {
                    const found = for (tasks.items) |prev| {
                        if (prev.id.len > 0 and eq(prev.id, dep_id)) {
                            try ctx.index.reference(prev.element, dep_id);
                            break prev.end;
                        }
                    } else return ctx.unresolved(dep_id);
                    dep_end = if (dep_end) |cur| @max(cur, found) else found;
                }
                start_day = dep_end orelse return bad;
            } else if (parseDate(p0)) |d| {
                start_day = d;
            } else return bad;

            const p1 = time_parts[1];
            if (parseDate(p1)) |d| {
                if (d < start_day) return bad;
                end_day = d;
            } else if (parseDurationDays(p1)) |dur| {
                end_day = start_day + dur;
            } else return bad;
        }

        task.element = try ctx.index.add(.task, task.id, s);
        ctx.index.entries.items[task.element.index()].scope = section;
        task.start = start_day;
        task.end = end_day;
        task.dur_label = try formatDuration(a, end_day - start_day, task.status == .milestone);
        last_end = end_day;
        try entries.append(a, .{ .task = tasks.items.len });
        try tasks.append(a, task);
    }
    if (tasks.items.len == 0) return bad;

    return .{ .title = title, .tasks = tasks.items, .entries = entries.items };
}

pub fn layout(ctx: *Ctx, model: Model) c.Err!Grid {
    const a = ctx.a;
    const title = model.title.text;
    const tasks = model.tasks;
    const entries = model.entries;
    const wrapped = try a.alloc([]const Str, tasks.len);
    var min_day = tasks[0].start;
    var max_day = tasks[0].end;
    var max_dur: usize = 0;
    for (tasks) |t| {
        min_day = @min(min_day, t.start);
        max_day = @max(max_day, t.end);
        max_dur = @max(max_dur, width(t.dur_label));
    }
    const span_days: i64 = @max(@as(i64, 1), max_day - min_day);

    const start_str = try formatDate(a, min_day);
    const end_str = try formatDate(a, max_day);
    const min_bar: usize = @max(@as(usize, 12), start_str.len + 2 + end_str.len);
    const suffix_w = max_dur + 1;
    const name_budget = @min(@as(usize, 28), ctx.cols -| (min_bar + suffix_w + 2));
    if (name_budget == 0) return error.TooWide;

    var max_name: usize = 0;
    var body_rows: usize = 0;
    for (entries) |entry| {
        switch (entry) {
            .section => body_rows += 1,
            .task => |ti| {
                wrapped[ti] = try c.wrapLines(a, tasks[ti].name, name_budget);
                max_name = @max(max_name, c.measureLines(wrapped[ti])[0]);
                body_rows += wrapped[ti].len;
            },
        }
    }
    const bar_x = max_name + 2;
    const avail_bar = ctx.cols -| (bar_x + suffix_w);
    if (avail_bar < min_bar) return error.TooWide;
    const bar_w = std.math.clamp(avail_bar, min_bar, 48);
    var w = bar_x + bar_w + suffix_w;
    for (entries) |entry| switch (entry) {
        .section => |sec| w = @max(w, width(sec.name)),
        .task => {},
    };
    const headings: []const Str = if (title.len > 0) try c.wrapLines(a, title, @min(w, ctx.cols)) else &.{};
    if (headings.len > 0) w = @max(w, c.measureLines(headings)[0]);

    var g = try Grid.init(ctx, w, headings.len + 2 + body_rows);
    g.owner = model.title.element;
    for (headings, 0..) |heading, row| g.write((w - width(heading)) / 2, row, heading, .title);
    g.owner = .none;

    // Date axis header aligned with the bar track.
    const axis_y = headings.len;
    g.write(bar_x, axis_y, start_str, .edgeLabel);
    g.write(bar_x + bar_w - end_str.len, axis_y, end_str, .edgeLabel);
    const rule_y = axis_y + 1;
    g.put(bar_x, rule_y, "├", .border);
    g.line(bar_x + 1, bar_x + bar_w - 1, rule_y, "─", .border);
    g.put(bar_x + bar_w - 1, rule_y, "┤", .border);

    var y = rule_y + 1;
    for (entries) |entry| {
        switch (entry) {
            .section => |sec| {
                g.owner = sec.element;
                g.write(0, y, sec.name, .title);
                y += 1;
            },
            .task => |ti| {
                const t = tasks[ti];
                g.owner = t.element;
                for (wrapped[ti], 0..) |line, j| g.write(0, y + j, line, .text);
                g.line(bar_x, bar_x + bar_w, y, "░", .border);
                const s_num: usize = @intCast(t.start - min_day);
                const e_num: usize = @intCast(t.end - min_day);
                const denom: usize = @intCast(span_days);
                const col0 = @min(bar_w - 1, (s_num * bar_w) / denom);
                if (t.status == .milestone or t.start == t.end) {
                    g.put(bar_x + col0, y, "◆", .edgeLabel);
                } else {
                    const col1 = @max(col0 + 1, @min(bar_w, (e_num * bar_w) / denom));
                    const glyph: Str = switch (t.status) {
                        .done => "▒",
                        .crit => "▓",
                        else => "█",
                    };
                    g.line(bar_x + col0, bar_x + col1, y, glyph, .edge);
                }
                g.write(bar_x + bar_w + 1, y, t.dur_label, .edgeLabel);
                y += wrapped[ti].len;
            },
        }
    }
    return g;
}
