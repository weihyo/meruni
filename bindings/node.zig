const std = @import("std");
const bridge = @import("bridge.zig");
const lib = @import("meruni");
const Str = []const u8;
const Ptr = *anyopaque;
const Value = ?*anyopaque;
const Callback = *const fn (Ptr, Ptr) callconv(.c) Value;

const napi_undefined: c_int = 0;

const napi_boolean: c_int = 2;
const napi_number: c_int = 3;
const napi_string: c_int = 4;
const napi_object: c_int = 6;

extern fn napi_get_cb_info(Ptr, Ptr, *usize, [*]Value, ?*Value, ?*Ptr) c_int;
extern fn napi_get_value_bool(Ptr, Value, *bool) c_int;
extern fn napi_get_value_string_utf8(Ptr, Value, ?[*]u8, usize, *usize) c_int;
extern fn napi_get_value_double(Ptr, Value, *f64) c_int;
extern fn napi_typeof(Ptr, Value, *c_int) c_int;
extern fn napi_is_array(Ptr, Value, *bool) c_int;
extern fn napi_open_handle_scope(Ptr, *?Ptr) c_int;
extern fn napi_close_handle_scope(Ptr, ?Ptr) c_int;
extern fn napi_get_property_names(Ptr, Value, *Value) c_int;
extern fn napi_get_array_length(Ptr, Value, *u32) c_int;
extern fn napi_get_element(Ptr, Value, u32, *Value) c_int;
extern fn napi_get_property(Ptr, Value, Value, *Value) c_int;
extern fn napi_set_element(Ptr, Value, u32, Value) c_int;
extern fn napi_set_named_property(Ptr, Value, [*:0]const u8, Value) c_int;
extern fn napi_set_property(Ptr, Value, Value, Value) c_int;
extern fn napi_create_object(Ptr, *Value) c_int;
extern fn napi_create_array_with_length(Ptr, usize, *Value) c_int;
extern fn napi_create_uint32(Ptr, u32, *Value) c_int;
extern fn napi_create_string_utf8(Ptr, [*]const u8, usize, *Value) c_int;
extern fn node_api_create_property_key_utf8(Ptr, [*]const u8, usize, *Value) c_int;
extern fn napi_create_function(Ptr, [*]const u8, usize, Callback, ?Ptr, *Value) c_int;
const Tag = extern struct { lo: u64, hi: u64 };
const tag = Tag{ .lo = 0x1508cf54b88f4d77, .hi = 0x957e1b0635fb8605 };
const Finalizer = *const fn (Ptr, Ptr, ?Ptr) callconv(.c) void;
extern fn napi_wrap(Ptr, Value, Ptr, Finalizer, ?Ptr, ?*Value) c_int;
extern fn napi_unwrap(Ptr, Value, *Ptr) c_int;
extern fn napi_type_tag_object(Ptr, Value, *const Tag) c_int;
extern fn napi_check_object_type_tag(Ptr, Value, *const Tag, *bool) c_int;
extern fn napi_get_null(Ptr, *Value) c_int;
extern fn napi_throw_error(Ptr, ?[*:0]const u8, [*:0]const u8) c_int;

fn check(status: c_int) !void {
    if (status != 0) return error.NodeApi;
}

const Host = struct {
    env: Ptr,
    values: [32]Value = undefined,
    n: usize = 0,

    fn slot(h: *Host) !*Value {
        if (h.n >= h.values.len) return error.NodeApi;
        h.n += 1;
        return &h.values[h.n - 1];
    }

    pub fn openScope(h: *Host) !?Ptr {
        var scope: ?Ptr = null;
        try check(napi_open_handle_scope(h.env, &scope));
        return scope;
    }

    pub fn closeScope(h: *Host, scope: ?Ptr) void {
        _ = napi_close_handle_scope(h.env, scope);
    }

    pub fn object(h: *Host) !void {
        try check(napi_create_object(h.env, try h.slot()));
    }

    pub fn array(h: *Host, n: usize) !void {
        try check(napi_create_array_with_length(h.env, n, try h.slot()));
    }

    pub fn string(h: *Host, s: Str) !void {
        try check(napi_create_string_utf8(h.env, s.ptr, s.len, try h.slot()));
    }

    pub const key = string;

    pub fn number(h: *Host, i: usize) !void {
        try check(napi_create_uint32(h.env, @intCast(i), try h.slot()));
    }

    pub const index = number;

    pub fn set(h: *Host) !void {
        if (h.n < 3) return error.NodeApi;
        h.n -= 2;
        try check(napi_set_property(h.env, h.values[h.n - 1], h.values[h.n], h.values[h.n + 1]));
    }

    // Span-heavy frames can contain thousands of tiny objects. Intern the
    // line keys and roles once per conversion, outside the per-row scope.
    pub fn lines(h: *Host, rows: []const lib.Line) !void {
        const env = h.env;
        const fields = [_]Str{ "text", "spans" };
        var names: [fields.len]Value = undefined;
        for (fields, &names) |s, *v| try check(node_api_create_property_key_utf8(env, s.ptr, s.len, v));
        const roles = @typeInfo(lib.Role).@"enum".field_names;
        var labels: [roles.len]Value = undefined;
        inline for (roles, &labels) |s, *v| try check(napi_create_string_utf8(env, s.ptr, s.len, v));
        const result = try h.slot();
        try check(napi_create_array_with_length(env, rows.len, result));
        for (rows, 0..) |line, y| {
            const scope = try h.openScope();
            defer h.closeScope(scope);
            var row: Value = null;
            var text: Value = null;
            var spans: Value = null;
            try check(napi_create_object(env, &row));
            try check(napi_create_string_utf8(env, line.text.ptr, line.text.len, &text));
            try check(napi_create_array_with_length(env, line.spans.len, &spans));
            var start: Value = null;
            try check(napi_create_uint32(env, 0, &start));
            for (line.spans, 0..) |span, i| {
                var entry: Value = null;
                var end: Value = null;
                try check(napi_create_array_with_length(env, if (span.style != null) 4 else 3, &entry));
                try check(napi_create_uint32(env, @intCast(span.end), &end));
                try check(napi_set_element(env, entry, 0, start));
                try check(napi_set_element(env, entry, 1, end));
                try check(napi_set_element(env, entry, 2, labels[@backingInt(span.role)]));
                if (span.style) |style| {
                    var style_id: Value = null;
                    try check(napi_create_uint32(env, style, &style_id));
                    try check(napi_set_element(env, entry, 3, style_id));
                }
                try check(napi_set_element(env, spans, @intCast(i), entry));
                start = end;
            }
            try check(napi_set_property(env, row, names[0], text));
            try check(napi_set_property(env, row, names[1], spans));
            try check(napi_set_element(env, result.*, @intCast(y), row));
        }
    }

    pub fn nothing(h: *Host) !void {
        try check(napi_get_null(h.env, try h.slot()));
    }

    pub fn publish(h: *Host, temp: *bridge.Handle, value: bridge.Handle) !void {
        temp.* = value;
        try h.object();
        const obj = h.values[0];
        try check(napi_type_tag_object(h.env, obj, &tag));
        switch (value) {
            .diagram => try install(h.env, obj, .diagram),
            .layout => try install(h.env, obj, .layout),
            else => unreachable,
        }
        const wrapper = try bridge.allocator.create(Wrapper);
        errdefer bridge.allocator.destroy(wrapper);
        wrapper.* = .{ .handle = value };
        try check(napi_wrap(h.env, obj, wrapper, finalize, null, null));
        temp.* = .empty;
    }

    fn kind(h: Host, v: Value) !c_int {
        var k: c_int = undefined;
        try check(napi_typeof(h.env, v, &k));
        return k;
    }
};

const Wrapper = struct {
    handle: bridge.Handle,
    busy: bool = false,
};

fn finalize(_: Ptr, data: Ptr, _: ?Ptr) callconv(.c) void {
    const wrapper: *Wrapper = @ptrCast(@alignCast(data));
    wrapper.handle.close();
    bridge.allocator.destroy(wrapper);
}

fn smallString(h: *Host, v: Value, buf: []u8) !?Str {
    if (try h.kind(v) != napi_string) return null;
    var len: usize = 0;
    try check(napi_get_value_string_utf8(h.env, v, null, 0, &len));
    if (len >= buf.len) return null;
    try check(napi_get_value_string_utf8(h.env, v, buf.ptr, buf.len, &len));
    return buf[0..len];
}

fn numeric(h: *Host, v: Value) !?f64 {
    if (try h.kind(v) != napi_number) return null;
    var n: f64 = undefined;
    try check(napi_get_value_double(h.env, v, &n));
    return n;
}

fn options(h: *Host, v: Value, args: *bridge.Args, comptime limits: bool) !bool {
    const kind = try h.kind(v);
    if (!limits and kind == napi_undefined) return true;
    if (kind != napi_object) return false;
    var array = false;
    try check(napi_is_array(h.env, v, &array));
    if (array) return false;
    var keys: Value = null;
    try check(napi_get_property_names(h.env, v, &keys));
    var count: u32 = 0;
    try check(napi_get_array_length(h.env, keys, &count));
    for (0..count) |i| {
        var k: Value = null;
        try check(napi_get_element(h.env, keys, @intCast(i), &k));
        var buf: [64]u8 = undefined;
        const name = try smallString(h, k, &buf) orelse return false;
        var val: Value = null;
        try check(napi_get_property(h.env, v, k, &val));
        const val_kind = try h.kind(val);
        if (limits) {
            if (val_kind == napi_undefined) {
                if (!bridge.hasLimit(name)) return false;
                continue;
            }
            if (bridge.setLimit(&args.run.limits, name, try numeric(h, val) orelse return false) != .ok) return false;
        } else if (std.mem.eql(u8, name, "limits")) {
            if (val_kind == napi_undefined) continue;
            if (!try options(h, val, args, true)) return false;
        } else if (args.op.paints() and std.mem.eql(u8, name, "palette")) {
            if (val_kind == napi_undefined) continue;
            var pal: [16]u8 = undefined;
            args.palette = bridge.parsePalette(try smallString(h, val, &pal) orelse return false) orelse return false;
        } else if (args.op.paints() and std.mem.eql(u8, name, "useClassColors")) {
            if (val_kind == napi_undefined) continue;
            if (val_kind != napi_boolean) return false;
            try check(napi_get_value_bool(h.env, val, &args.colors));
        } else if (args.hasAxis(name)) {
            if (val_kind == napi_undefined) continue;
            if (!args.axis(name, try numeric(h, val) orelse return false)) return false;
        } else return false;
    }
    return true;
}

fn run(h: *Host, info: Ptr, op: bridge.Operation) !void {
    var argv: [3]Value = undefined;
    var argc: usize = argv.len;
    var receiver: Value = null;
    try check(napi_get_cb_info(h.env, info, &argc, &argv, &receiver, null));
    const required = if (op.input()) @as(usize, 1) else op.numbers();
    if (argc < required or argc > required + @as(usize, @intFromBool(op.options()))) return bridge.invalid(h, op);
    var args = bridge.Args{ .op = op };
    if (argc > required and !try options(h, argv[required], &args, false)) return bridge.invalid(h, op);
    for (0..op.numbers()) |i| {
        const val = try numeric(h, argv[i]) orelse return bridge.invalid(h, op);
        args.coords[i] = bridge.columns(val) orelse return bridge.invalid(h, op);
    }

    var temp: bridge.Handle = .empty;
    defer temp.close();
    if (op.input()) {
        if (try h.kind(argv[0]) != napi_string) return bridge.invalid(h, op);
        var len: usize = 0;
        try check(napi_get_value_string_utf8(h.env, argv[0], null, 0, &len));
        const limit = args.run.limits.max_input_bytes;
        if (len > limit) return bridge.fail(h, .{ .stage = .parse, .reason = .{ .limit_exceeded = .{ .resource = .input_bytes, .maximum = limit } } });
        const buf = try bridge.allocator.alloc(u8, len + 1);
        defer bridge.allocator.free(buf);
        try check(napi_get_value_string_utf8(h.env, argv[0], buf.ptr, buf.len, &len));
        args.source = buf[0..len];
        return bridge.execute(h, args, null, &temp);
    }
    // A getter in the options object may have closed the receiver. Unwrap
    // only after argument conversion, and never trust another addon's wrap.
    if (try h.kind(receiver) != napi_object) return bridge.invalid(h, op);
    var ours = false;
    try check(napi_check_object_type_tag(h.env, receiver, &tag, &ours));
    if (!ours) return bridge.invalid(h, op);
    var data: Ptr = undefined;
    try check(napi_unwrap(h.env, receiver, &data));
    const wrapper: *Wrapper = @ptrCast(@alignCast(data));
    if (wrapper.busy) return bridge.invalid(h, op);
    wrapper.busy = true;
    defer wrapper.busy = false;
    return bridge.execute(h, args, &wrapper.handle, &temp);
}

fn callback(comptime op: bridge.Operation) Callback {
    return struct {
        fn call(env: Ptr, info: Ptr) callconv(.c) Value {
            var h = Host{ .env = env };
            run(&h, info, op) catch |err| {
                _ = napi_throw_error(env, null, if (err == error.OutOfMemory) "meruni: out of memory" else "meruni: Node-API call failed");
                return null;
            };
            std.debug.assert(h.n == 1);
            return h.values[0];
        }
    }.call;
}

fn install(env: Ptr, obj: Value, comptime kind: bridge.Kind) !void {
    inline for (comptime bridge.methods(kind)) |op| {
        const name = comptime op.name();
        var method: Value = null;
        try check(napi_create_function(env, name.ptr, name.len, callback(op), null, &method));
        try check(napi_set_named_property(env, obj, name.ptr, method));
    }
}

// node_api_create_property_key_utf8 is stable as of Node-API 10.
export fn node_api_module_get_api_version_v1() i32 {
    return 10;
}

export fn napi_register_module_v1(env: Ptr, exports: Value) Value {
    install(env, exports, .module) catch return null;
    return exports;
}
