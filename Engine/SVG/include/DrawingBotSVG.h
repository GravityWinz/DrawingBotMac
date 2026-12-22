#ifndef DRAWING_BOT_SVG_H
#define DRAWING_BOT_SVG_H
#include <stddef.h>
#include <stdint.h>

typedef struct DBMSVGOutput DBMSVGOutput;
typedef struct {
    uint32_t offset, count;
} DBMSVGRange;
typedef struct {
    DBMSVGRange id, color;
    double width_mm;
} DBMSVGPen;
typedef struct {
    DBMSVGRange id, group_id;
    uint32_t pen_index;
    DBMSVGRange segments;
} DBMSVGStroke;
typedef struct {
    double x1, y1, x2, y2;
} DBMSVGSegment;

/* All arrays are borrowed for the call. Strings are UTF-8 ranges into the
 * string buffer. Segments are contiguous stroke ranges in emission order.
 * On success output owns the generated SVG; on error it is NULL.
 * Codes: 0 success, 1 invalid geometry, 2 resource limit, 3 internal failure. */
int32_t dbm_svg_export(double width_mm, double height_mm,
    const DBMSVGPen *pens, size_t pen_count, const DBMSVGStroke *strokes, size_t stroke_count,
    const DBMSVGSegment *segments, size_t segment_count, const uint8_t *strings, size_t string_count,
    DBMSVGOutput **output);
const uint8_t *dbm_svg_bytes(const DBMSVGOutput *output, size_t *count);
void dbm_svg_close(DBMSVGOutput *output);
#endif
