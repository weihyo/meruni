// Tiny runner for hosts with liblua5.4 but without the standalone Lua command.
// Lua itself loads the Zig module via require(), not this runner.
#include <stdint.h>
#include <stdio.h>

typedef struct lua_State lua_State;
typedef intptr_t lua_KContext;
typedef int (*lua_KFunction)(lua_State *, int, lua_KContext);
extern lua_State *luaL_newstate(void);
extern void luaL_openlibs(lua_State *);
extern void lua_close(lua_State *);
extern int luaL_loadfilex(lua_State *, const char *, const char *);
extern int lua_pcallk(lua_State *, int, int, int, lua_KContext, lua_KFunction);
extern const char *lua_tolstring(lua_State *, int, size_t *);

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    lua_State *L = luaL_newstate();
    if (!L) return 2;
    luaL_openlibs(L);
    int err = luaL_loadfilex(L, argv[1], NULL);
    if (!err) err = lua_pcallk(L, 0, 0, 0, 0, NULL);
    if (err) {
        const char *details = lua_tolstring(L, -1, NULL);
        fprintf(stderr, "%s\n", details ? details : "Lua failed");
    }
    lua_close(L);
    return err != 0;
}
