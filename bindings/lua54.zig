//! Separate ABI: Lua 5.4 exports lua_tonumberx, not lua_tonumber.
pub const lua54 = true;
comptime {
    _ = @import("lua.zig");
}
