//! Each allocating operation creates its Lua owner before entering the core.
//! The finalizer can thus release the result even if VM allocation longjmps.
const std = @import("std");
const v54 = @hasDecl(@import("root"), "lua54");
const bridge = @import("bridge.zig");
const L = *anyopaque;
const Callback = *const fn (L) callconv(.c) c_int;

const lua_tnil: c_int = 0;
const lua_tboolean: c_int = 1;
const lua_tnumber: c_int = 3;
const lua_tstring: c_int = 4;
const lua_ttable: c_int = 5;

extern fn lua_gettop(L) c_int;
extern fn lua_settop(L, c_int) void;
extern fn lua_checkstack(L, c_int) c_int;
extern fn lua_type(L, c_int) c_int;
extern fn lua_toboolean(L, c_int) c_int;
extern fn lua_tolstring(L, c_int, *usize) ?[*]const u8;
extern fn lua_createtable(L, c_int, c_int) void;
extern fn lua_pushlstring(L, [*]const u8, usize) if (v54) [*]const u8 else void;
extern fn lua_pushnumber(L, f64) void;
extern fn lua_pushinteger(L, i64) void;
extern fn lua_pushnil(L) void;
extern fn lua_pushcclosure(L, Callback, c_int) void;
extern fn lua_next(L, c_int) c_int;
extern fn lua_error(L) c_int;
extern fn lua_tonumberx(L, c_int, ?*c_int) f64;
extern fn lua_rawset(L, c_int) void;
extern fn lua_tonumber(L, c_int) f64;

extern fn lua_newuserdata(L, usize) *anyopaque;
extern fn lua_newuserdatauv(L, usize, c_int) *anyopaque;
extern fn lua_touserdata(L, c_int) ?*anyopaque;
extern fn lua_getmetatable(L, c_int) c_int;
extern fn lua_setmetatable(L, c_int) c_int;
extern fn lua_rawequal(L, c_int, c_int) c_int;
extern fn luaL_newmetatable(L, [*:0]const u8) c_int;
extern fn lua_objlen(L, c_int) usize;
extern fn lua_rawlen(L, c_int) usize;
const lua_tuserdata: c_int = 7;
const Str = []const u8;

fn key(l: L, s: Str) void {
    _ = lua_pushlstring(l, s.ptr, s.len);
}

const Host = struct {
    l: L,
    pub fn object(h: Host) !void {
        lua_createtable(h.l, 0, 4);
    }
    pub fn array(h: Host, n: usize) !void {
        lua_createtable(h.l, @intCast(n), 0);
    }
    pub fn string(h: Host, s: []const u8) !void {
        _ = lua_pushlstring(h.l, s.ptr, s.len);
    }
    pub const key = Host.string;
    pub fn number(h: Host, n: usize) !void {
        if (v54) lua_pushinteger(h.l, @intCast(n)) else lua_pushnumber(h.l, @floatFromInt(n));
    }
    pub fn index(h: Host, i: usize) !void {
        try h.number(i + 1);
    }
    pub fn set(h: Host) !void {
        lua_rawset(h.l, -3);
    }
    pub fn nothing(h: Host) !void {
        lua_pushnil(h.l);
    }
    pub fn openScope(_: Host) !void {}
    pub fn closeScope(_: Host, _: void) void {}
    pub fn publish(_: Host, temp: *bridge.Handle, value: bridge.Handle) !void {
        temp.* = value;
    }
};

fn number(l: L, idx: c_int) ?f64 {
    if (lua_type(l, idx) != lua_tnumber) return null;
    return if (v54) lua_tonumberx(l, idx, null) else lua_tonumber(l, idx);
}
fn string(l: L, idx: c_int) ?Str {
    if (lua_type(l, idx) != lua_tstring) return null;
    var n: usize = 0;
    const ptr = lua_tolstring(l, idx, &n) orelse return null;
    return ptr[0..n];
}
fn options(l: L, idx: c_int, args: *bridge.Args, comptime limits: bool) bool {
    if (!limits and lua_type(l, idx) == lua_tnil) return true;
    if (lua_type(l, idx) != lua_ttable) return false;
    const top = lua_gettop(l);
    defer lua_settop(l, top);
    lua_pushnil(l);
    while (lua_next(l, idx) != 0) {
        const name = string(l, -2) orelse return false;
        if (limits) {
            if (bridge.setLimit(&args.run.limits, name, number(l, -1) orelse return false) != .ok) return false;
        } else if (std.mem.eql(u8, name, "limits")) {
            if (!options(l, lua_gettop(l), args, true)) return false;
        } else if (args.op.paints() and std.mem.eql(u8, name, "palette")) {
            args.palette = bridge.parsePalette(string(l, -1) orelse return false) orelse return false;
        } else if (args.op.paints() and std.mem.eql(u8, name, "useClassColors")) {
            if (lua_type(l, -1) != lua_tboolean) return false;
            args.colors = lua_toboolean(l, -1) != 0;
        } else if (!args.axis(name, number(l, -1) orelse return false)) return false;
        lua_settop(l, -2);
    }
    return true;
}

fn typeName(comptime kind: bridge.Kind) [:0]const u8 {
    return "meruni.core." ++ @tagName(kind);
}

fn unwrap(l: L, comptime kind: bridge.Kind) ?*bridge.Handle {
    if (lua_type(l, 1) != lua_tuserdata) return null;
    const size = if (v54) lua_rawlen(l, 1) else lua_objlen(l, 1);
    if (size != @sizeOf(bridge.Handle) or lua_getmetatable(l, 1) == 0) return null;
    defer lua_settop(l, -3);
    _ = luaL_newmetatable(l, typeName(kind));
    if (lua_rawequal(l, -1, -2) == 0) return null;
    return @ptrCast(@alignCast(lua_touserdata(l, 1) orelse return null));
}

fn owner(l: L, comptime kind: bridge.Kind) *bridge.Handle {
    const size = @sizeOf(bridge.Handle);
    const data = if (v54) lua_newuserdatauv(l, size, 0) else lua_newuserdata(l, size);
    const handle: *bridge.Handle = @ptrCast(@alignCast(data));
    handle.* = .empty;
    _ = luaL_newmetatable(l, typeName(kind));
    _ = lua_setmetatable(l, -2);
    return handle;
}

fn run(h: Host, comptime kind: bridge.Kind, comptime op: bridge.Operation) !void {
    const l = h.l;
    if (lua_checkstack(l, 32) == 0) return error.LuaStack;
    const argc: usize = @intCast(lua_gettop(l));
    const required = 1 + op.numbers();
    if (argc < required or argc > required + @as(usize, @intFromBool(op.options()))) return bridge.invalid(h, op);
    var args = bridge.Args{ .op = op };
    if (argc > required and !options(l, @intCast(argc), &args, false)) return bridge.invalid(h, op);
    if (op.input()) args.source = string(l, 1) orelse return bridge.invalid(h, op);
    for (0..op.numbers()) |i| {
        const n = number(l, @intCast(i + 2)) orelse return bridge.invalid(h, op);
        args.coords[i] = bridge.columns(n) orelse return bridge.invalid(h, op);
    }
    const receiver = if (kind == .module) null else unwrap(l, kind) orelse return bridge.invalid(h, op);
    var empty: bridge.Handle = .empty;
    const temp = switch (op) {
        .parse => owner(l, .diagram),
        .layout => owner(l, .layout),
        .render, .renderLayout, .renderDiagram => owner(l, .module),
        else => &empty,
    };
    return bridge.execute(h, args, receiver, temp);
}

fn callback(comptime kind: bridge.Kind, comptime op: bridge.Operation) Callback {
    return struct {
        fn call(l: L) callconv(.c) c_int {
            run(.{ .l = l }, kind, op) catch {
                key(l, "meruni: Lua stack overflow");
                return lua_error(l);
            };
            return 1;
        }
    }.call;
}
fn install(l: L, comptime kind: bridge.Kind) void {
    lua_createtable(l, 0, @intCast(bridge.methods(kind).len));
    inline for (comptime bridge.methods(kind)) |op| {
        key(l, op.name());
        lua_pushcclosure(l, callback(kind, op), 0);
        lua_rawset(l, -3);
    }
}

export fn luaopen_meruni_native(l: L) c_int {
    inline for (.{ bridge.Kind.module, bridge.Kind.diagram, bridge.Kind.layout }) |kind| {
        if (luaL_newmetatable(l, typeName(kind)) != 0) {
            key(l, "__gc");
            lua_pushcclosure(l, struct {
                fn gc(state: L) callconv(.c) c_int {
                    if (unwrap(state, kind)) |handle| handle.close();
                    return 0;
                }
            }.gc, 0);
            lua_rawset(l, -3);
            key(l, "__metatable");
            key(l, typeName(kind));
            lua_rawset(l, -3);
            if (kind != .module) {
                key(l, "__index");
                install(l, kind);
                lua_rawset(l, -3);
            }
        }
        lua_settop(l, -2);
    }
    install(l, .module);
    return 1;
}
