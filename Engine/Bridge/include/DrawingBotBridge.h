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
    DBM_ENGINE_FAILED = 4,
    DBM_CANCELLED = 5
};

/* Takes a readable, NUL-terminated UTF-8 path. On success, out_plot receives
 * an owned handle. On failure, it receives NULL. */
int32_t dbm_plot_open(const char *path, uint32_t line_limit, DBMPlot **out_plot);

typedef struct {
    double width_mm, height_mm, margin_mm, pen_width_mm;
    int64_t seed;
    uint32_t line_limit, min_length, max_length;
} DBMSettings;

typedef struct {
    uint32_t width, height, source_width, source_height, clip_left, clip_top, clip_width, clip_height;
    uint32_t stroke_count, segment_count;
} DBMPlotInfo;

typedef struct {
    const uint8_t *bytes;
    size_t count;
} DBMBytes;

enum {
    DBM_PREPARATION = 1,
    DBM_SEED_SEARCH = 2,
    DBM_GENERATION = 3,
    DBM_FINALIZATION = 4
};

/* Runs synchronously. Checkpoint is called serially on this thread during
 * computation and may request cancellation by returning nonzero. The function
 * borrows context until it returns. On success, out_plot receives an owned
 * handle, and out_info describes the immutable stream. */
typedef int32_t (*DBMCheckpoint)(void *context, uint32_t stage, uint32_t generated_segments);
int32_t dbm_run_open(const char *path, const DBMSettings *settings, DBMCheckpoint checkpoint,
                     void *context, DBMPlot **out_plot, DBMPlotInfo *out_info);

/* ID and group are UTF-8 borrows valid until the handle is closed. An absent
 * group has count zero. Lookups use an exclusive live handle. */
int32_t dbm_plot_ids(const DBMPlot *plot, uint32_t stroke_index, DBMBytes *id, DBMBytes *group);
DBMBytes dbm_engine_provenance(void);

/* Uses an exclusive live handle and caller-owned writable storage.
 * out_count is zero on end of stream or failure.
 * Capacity must be between 1 and 4096. */
int32_t dbm_plot_next(DBMPlot *plot, DBMSegment *out_segments, size_t capacity, size_t *out_count);

/* Releases an owned handle exactly once. NULL is accepted. */
void dbm_plot_close(DBMPlot *plot);

#endif
