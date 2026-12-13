#ifndef MERUNI_H
#define MERUNI_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

/* All offsets, indices and coordinates start at zero. Strings are UTF-8
 * byte slices, not NUL terminated. Ranges are half-open. */
typedef struct meruni_diagram meruni_diagram;
typedef struct meruni_layout meruni_layout;
typedef struct meruni_frame meruni_frame;
typedef struct meruni_cancel meruni_cancel;
typedef struct { const uint8_t *ptr; size_t len; } meruni_string;
typedef struct { size_t start, end; } meruni_range;
typedef struct { size_t width, height; } meruni_size;
typedef struct { size_t peak, retained; } meruni_memory;
typedef struct { size_t x, y, width, height; } meruni_rect;

typedef struct {
    size_t max_bytes;
    size_t max_candidates;
    size_t max_output_bytes;
    size_t max_input_bytes;
    size_t max_cells;
    size_t max_nodes;
    size_t max_edges;
    size_t max_scopes;
    size_t max_participants;
    size_t max_sequence_items;
    size_t max_activations;
    size_t max_pie_slices;
    size_t max_class_defs;
    size_t max_timeline_rows;
    size_t max_mindmap_nodes;
    size_t max_mindmap_depth;
    size_t max_git_branches;
    size_t max_git_commits;
    size_t max_box_members;
    size_t max_gantt_tasks;
    size_t max_xy_points;
    size_t max_search_steps;
} meruni_limits;

typedef struct {
    meruni_limits limits;
    const meruni_cancel *cancel;
    size_t columns, rows;
    uint8_t has_columns, has_rows;
} meruni_options;

typedef struct {
    meruni_string stage, code, message, expected, resource;
    meruni_range range;
    size_t maximum, columns, rows;
    uint8_t has_range, has_maximum, has_columns, has_rows;
} meruni_failure;

/* Pass NULL for default options, or initialize before overriding any fields.
 * Zero is a real limit. Keep a cancellation flag alive until all users return. */
void meruni_options_init(meruni_options *);
meruni_cancel *meruni_cancel_create(void);
void meruni_cancel_request(meruni_cancel *);
void meruni_cancel_release(meruni_cancel *);

/* Constructors return 1 on success, or 0 and a NULL output on failure.
 * The optional failure record contains only values and static strings.
 * The source is borrowed for the call. Release each successful result once;
 * layouts retain their diagram, frames own their complete display data. */
int meruni_parse(const uint8_t *, size_t, const meruni_options *, meruni_diagram **, meruni_failure *);
int meruni_layout_create(const meruni_diagram *, const meruni_options *, meruni_layout **, meruni_failure *);
int meruni_frame_create(const meruni_layout *, const meruni_options *, meruni_frame **, meruni_failure *);
int meruni_render(const uint8_t *, size_t, const meruni_options *, meruni_frame **, meruni_failure *);
int meruni_diagram_render(const meruni_diagram *, const meruni_options *, meruni_frame **, meruni_failure *);
void meruni_diagram_release(meruni_diagram *);
void meruni_layout_release(meruni_layout *);
void meruni_frame_release(meruni_frame *);

/* Queries borrow a live handle. Returned slices expire with that handle.
 * Indexed getters return 0 for an unknown index. UINT32_MAX denotes an
 * absent representative, relationship endpoint, or style index. */
typedef struct {
    uint32_t id, representative, ends[2];
    meruni_string kind, key, scope, marks[2], cards[2];
    const meruni_range *ranges;
    size_t range_count;
    meruni_string visibility; /* Layout only: visible, hidden or collapsed. */
} meruni_element;
typedef struct { meruni_string role; const uint32_t *ids; size_t count; } meruni_hits;
typedef struct { size_t row, op; } meruni_cursor;
typedef struct { size_t x, y, remaining; uint8_t direction, state; } meruni_path_cursor;
typedef struct { size_t x, y; } meruni_point;
typedef struct { meruni_point from, to; } meruni_segment;
typedef struct { meruni_rect rect; meruni_string role; } meruni_region;
typedef struct { meruni_string text; size_t span_count; } meruni_line;
typedef struct { size_t start, end; meruni_string role; uint32_t style; } meruni_span;
typedef struct { meruni_string href; size_t class_count; } meruni_style;
typedef struct { meruni_string name; size_t property_count; } meruni_definition;
typedef struct { meruni_string name, value; } meruni_property;
typedef struct {
    meruni_string kind, message;
    meruni_range range;
    uint8_t has_range;
} meruni_diagnostic;

meruni_string meruni_diagram_source(const meruni_diagram *);
size_t meruni_diagram_count(const meruni_diagram *);
int meruni_diagram_element(const meruni_diagram *, uint32_t, meruni_element *);
/* Initialize the cursor to zero. Iterate until the getter returns 0. */
int meruni_diagram_next_at(const meruni_diagram *, size_t byte, size_t *cursor, meruni_element *);
meruni_size meruni_layout_size(const meruni_layout *);
int meruni_layout_element(const meruni_layout *, uint32_t, meruni_element *);
int meruni_layout_next_region(const meruni_layout *, uint32_t, meruni_cursor *, meruni_region *);
/* Initialize each path cursor to zero. Both endpoint cells are included. */
int meruni_layout_next_segment(const meruni_layout *, uint32_t, meruni_path_cursor *, meruni_segment *);
meruni_hits meruni_layout_hit(const meruni_layout *, size_t x, size_t y);

meruni_size meruni_frame_size(const meruni_frame *);
int meruni_frame_line(const meruni_frame *, size_t row, meruni_line *);
int meruni_frame_span(const meruni_frame *, size_t row, size_t index, meruni_span *);
size_t meruni_frame_style_count(const meruni_frame *);
int meruni_frame_style(const meruni_frame *, size_t, meruni_style *);
int meruni_frame_class(const meruni_frame *, size_t style, size_t index, meruni_string *);
size_t meruni_frame_definition_count(const meruni_frame *);
int meruni_frame_definition(const meruni_frame *, size_t, meruni_definition *);
int meruni_frame_property(const meruni_frame *, size_t definition, size_t index, meruni_property *);

meruni_memory meruni_diagram_memory(const meruni_diagram *);
int meruni_diagram_diagnostic(const meruni_diagram *, size_t index, meruni_diagnostic *);
meruni_memory meruni_layout_memory(const meruni_layout *);
int meruni_layout_diagnostic(const meruni_layout *, size_t index, meruni_diagnostic *);
meruni_memory meruni_frame_memory(const meruni_frame *);
int meruni_frame_diagnostic(const meruni_frame *, size_t index, meruni_diagnostic *);

#ifdef __cplusplus
}
#endif
#endif
