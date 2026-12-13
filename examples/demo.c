// Build against the installed header and the matching dynamic library.
#include "meruni.h"
#include <stdio.h>
#include <string.h>

static int report(const meruni_failure *error) {
    fwrite(error->code.ptr, 1, error->code.len, stderr);
    fputc('\n', stderr);
    return 1;
}

int main(void) {
    const char *source = "flowchart LR; A[Client] --> B[Server]";
    meruni_diagram *diagram;
    meruni_failure error;
    if (!meruni_parse((const uint8_t *)source, strlen(source), NULL, &diagram, &error))
        return report(&error);

    meruni_options options;
    meruni_options_init(&options);
    options.has_columns = options.has_rows = 1;
    options.columns = 40;
    options.rows = 3;
    meruni_layout *layout;
    int fits = meruni_layout_create(diagram, &options, &layout, &error);
    meruni_diagram_release(diagram);
    if (!fits) return report(&error);

    meruni_size size = meruni_layout_size(layout);
    meruni_frame *frame;
    int painted = meruni_frame_create(layout, NULL, &frame, &error);
    meruni_layout_release(layout);
    if (!painted) return report(&error);

    for (size_t i = 0; i < size.height; ++i) {
        meruni_line line;
        if (!meruni_frame_line(frame, i, &line)) {
            meruni_frame_release(frame);
            return 1;
        }
        fwrite(line.text.ptr, 1, line.text.len, stdout);
        fputc('\n', stdout);
    }
    meruni_frame_release(frame);
    return 0;
}
