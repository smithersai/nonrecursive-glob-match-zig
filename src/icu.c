// SPDX-License-Identifier: BlueOak-1.0.0
// Keep ICU's versioned ABI and string encodings behind a small C boundary.
#include <unicode/uchar.h>
#include <unicode/unorm2.h>
#include <unicode/uset.h>
#include <stdint.h>

uint32_t glob_fold(uint32_t c) { return u_foldCase(c, U_FOLD_CASE_DEFAULT); }

int32_t glob_normalize(int form, const UChar *src, int32_t n, UChar *dst, int32_t cap) {
    UErrorCode status = U_ZERO_ERROR;
    const UNormalizer2 *norm;
    switch (form) {
        case 1: norm = unorm2_getNFCInstance(&status); break;
        case 2: norm = unorm2_getNFDInstance(&status); break;
        case 3: norm = unorm2_getNFKCInstance(&status); break;
        case 4: norm = unorm2_getNFKDInstance(&status); break;
        default: return -1;
    }
    if (U_FAILURE(status)) return -1;
    int32_t len = unorm2_normalize(norm, src, n, dst, cap, &status);
    return U_SUCCESS(status) || status == U_BUFFER_OVERFLOW_ERROR ? len : -1;
}

USet *glob_set(void) { return uset_openEmpty(); }
void glob_free(USet *set) { uset_close(set); }
void glob_add(USet *set, uint32_t a, uint32_t b) { uset_addRange(set, a, b); }
void glob_close_case(USet *set) { uset_closeOver(set, USET_CASE_INSENSITIVE); }
int glob_has(const USet *set, uint32_t c) { return uset_contains(set, c); }

int glob_property(USet *set, const char *pattern) {
    UChar buf[64];
    int n = 0;
    while (pattern[n] && n < 63) {
        buf[n] = (unsigned char)pattern[n];
        n++;
    }
    UErrorCode status = U_ZERO_ERROR;
    USet *part = uset_openPattern(buf, n, &status);
    if (U_FAILURE(status)) {
        uset_close(part);
        return 0;
    }
    uset_addAll(set, part);
    uset_close(part);
    return 1;
}
