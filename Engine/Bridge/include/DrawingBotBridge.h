#ifndef DRAWING_BOT_BRIDGE_H
#define DRAWING_BOT_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

typedef struct DBMPlot DBMPlot;

typedef struct {
    double x1, y1, x2, y2;
    uint32_t stroke_index, segment_offset;
} DBMSegment;

enum {
    DBM_SUCCESS = 0,
    DBM_INVALID_INPUT = 1,
    DBM_SOURCE_UNAVAILABLE = 2,
    DBM_RESOURCE_LIMIT = 3,
    DBM_ENGINE_FAILED = 4
};

/* Takes a readable, NUL-terminated UTF-8 path. On success, out_plot receives
 * an owned handle. On failure, it receives NULL. */
int32_t dbm_plot_open(const char *path, uint32_t line_limit, DBMPlot **out_plot);

/* Uses an exclusive live handle and caller-owned writable storage.
 * out_count is zero on end of stream or failure.
 * Capacity must be between 1 and 4096. */
int32_t dbm_plot_next(DBMPlot *plot, DBMSegment *out_segments, size_t capacity, size_t *out_count);

/* Releases an owned handle exactly once. NULL is accepted. */
void dbm_plot_close(DBMPlot *plot);

#endif
