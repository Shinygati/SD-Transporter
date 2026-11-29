/* GNU Unifont 18.0.01 glyph subset. See UNIFONT-LICENSE.txt. */
#ifndef COMPANION_FONT_H
#define COMPANION_FONT_H
#include <stdint.h>

/* UTF-8 input from labels, paths and HGSS names. */
static inline unsigned companionNextGlyph(const char **cursor) {
    const unsigned char *p = (const unsigned char *)*cursor;
    unsigned ch = *p++;
    if (ch < 0x80) {
        *cursor = (const char *)p;
        return ch;
    }
    unsigned tail = ch >= 0xc2 && ch <= 0xdf ? 1 : ch >= 0xe0 && ch <= 0xef ? 2 : 0;
    unsigned cp = ch & (tail == 1 ? 31 : 15);
    if (tail) {
        for (unsigned i = 0; i < tail; i++) {
            if ((*p & 0xc0) != 0x80) {
                *cursor = (const char *)p;
                return '?';
            }
            cp = (cp << 6) | (*p++ & 63);
        }
    } else {
        while ((*p & 0xc0) == 0x80) p++;
    }
    *cursor = (const char *)p;
    return tail ? cp : '?';
}

static inline const uint8_t *companionGlyph(unsigned cp) {
    static const uint8_t font[] = {
#embed "companion_font.bin"
    };
    enum { RECORD_SIZE = 35 };
    unsigned low = 0, high = sizeof(font) / RECORD_SIZE;
    while (low < high) {
        unsigned middle = (low + high) / 2;
        const uint8_t *entry = font + middle * RECORD_SIZE;
        unsigned key = entry[0] | entry[1] << 8;
        if (cp == key) return entry + 2;
        if (cp < key) high = middle;
        else low = middle + 1;
    }
    return 0;
}

static inline int companionWideText(const char *text) {
    while (*text)
        if (companionNextGlyph(&text) >= 0x3000)
            return 1;
    return 0;
}

/* Compress 16 bitmap rows to 12, retaining thin strokes during reduction. */
static inline unsigned companionGlyphRow(const uint8_t *glyph, unsigned row) {
    unsigned mask = 0;
    for (unsigned y = row * 16 / 12; y < (row + 1) * 16 / 12; y++)
        mask |= glyph[1 + y * 2] << 8 | glyph[2 + y * 2];
    unsigned width = glyph[0] == 16 ? 12 : 8, output = 0;
    for (unsigned x = 0; x < width; x++) {
        unsigned source = x * glyph[0] / width;
        unsigned end = (x + 1) * glyph[0] / width;
        for (; source < end; source++)
            if (mask & (0x8000u >> source)) output |= 1u << x;
    }
    return output;
}
#endif
