/* Decode fixed-width HGSS game text to UTF-8. GPL-3.0-or-later. */
#ifndef HGSS_TEXT_H
#define HGSS_TEXT_H
#include <stdint.h>
#include "hgss_text_table.h"

/* The output buffer must hold three bytes per input character and a NUL. */
static inline void hgssDecodeText(const uint8_t *p, unsigned n, char *out) {
    for (unsigned i = 0; i < n; i++) {
        unsigned code = p[i * 2] | p[i * 2 + 1] << 8;
        if (!code || code == 0xffff)
            break;
        unsigned cp = code < sizeof(hgssTextTable) / sizeof(*hgssTextTable)
                        ? hgssTextTable[code] : 0;
        if (!cp) cp = '?';
        if (cp < 0x80) {
            *out++ = (char)cp;
        } else {
            if (cp >= 0x800) {
                *out++ = (char)(0xe0 | (cp >> 12));
                *out++ = (char)(0x80 | ((cp >> 6) & 63));
            } else {
                *out++ = (char)(0xc0 | (cp >> 6));
            }
            *out++ = (char)(0x80 | (cp & 63));
        }
    }
    *out = 0;
}
#endif
