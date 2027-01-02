#include <assert.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <windows.h>
#include "meruni.h"

int main(int argc, char **argv) {
    assert(argc == 2);
    HMODULE mod = LoadLibraryA(argv[1]);
    assert(mod != NULL);
    #define LOAD(fn) __typeof__(&fn) fn##_ptr = (__typeof__(&fn))(void *)GetProcAddress(mod, #fn); assert(fn##_ptr)
    LOAD(meruni_options_init);
    LOAD(meruni_render);
    LOAD(meruni_frame_size);
    LOAD(meruni_frame_line);
    LOAD(meruni_frame_release);

    const uint8_t src[] = "flowchart LR; A --> B";
    meruni_options opt;
    meruni_options_init_ptr(&opt);
    meruni_frame *frame = NULL;
    meruni_failure failure;
    assert(meruni_render_ptr(src, sizeof(src)-1, &opt, &frame, &failure));
    assert(frame && meruni_frame_size_ptr(frame).width == 17);
    meruni_line line;
    assert(meruni_frame_line_ptr(frame, 1, &line) && line.span_count > 0);
    meruni_frame_release_ptr(frame);

    opt.limits.max_input_bytes = 4;
    assert(!meruni_render_ptr(src, sizeof(src)-1, &opt, &frame, &failure));
    assert(!frame && failure.has_maximum && failure.maximum == 4);
    assert(failure.code.len == strlen("limit_exceeded"));
    assert(!memcmp(failure.code.ptr, "limit_exceeded", failure.code.len));
    FreeLibrary(mod);
    puts("Windows C ABI runtime smoke test passed.");
    return 0;
}
