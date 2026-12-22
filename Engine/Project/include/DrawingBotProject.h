#ifndef DRAWING_BOT_PROJECT_H
#define DRAWING_BOT_PROJECT_H
#include <stddef.h>
#include <stdint.h>
/* Borrows UTF-8 bytes for this call. 0 valid, 1 invalid, 2 unsupported version, 3 resource limit. */
int32_t dbm_project_validate(const uint8_t *bytes, size_t count);
#endif
