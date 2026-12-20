/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Host test of pmcp_scale.c (AID map scale): file contents -> percent -> DPI. Run by test/run_scale_test.sh. */
#include "pmcp_scale.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int fails, oks;
static const char *g_path;

static void put(const char *bytes, size_t n)
{
    FILE *f = fopen(g_path, "wb");
    if (f == NULL) { perror(g_path); exit(2); }
    fwrite(bytes, 1, n, f);
    fclose(f);
}

static void check(const char *name, const char *bytes, size_t n, unsigned want_pct, const char *want_why, unsigned want_dpi)
{
    const char *why = "?";
    unsigned pct, dpi;
    if (bytes != NULL) put(bytes, n); else remove(g_path);
    pct = pmcp_scale_percent(&why);
    dpi = pmcp_scale_dpi(138u, pct);
    if (pct == want_pct && strcmp(why, want_why) == 0 && dpi == want_dpi) {
        printf("ok    %-22s percent=%u source=%s dpi=%u\n", name, pct, why, dpi); oks++;
    } else {
        printf("FAIL  %-22s percent=%u (want %u) source=%s (want %s) dpi=%u (want %u)\n", name, pct, want_pct, why, want_why,
               dpi, want_dpi); fails++;
    }
}

#define S(x) x, sizeof x - 1

int main(void)
{
    g_path = getenv("GAL_PMCP_SCALE_FILE");
    if (g_path == NULL) { fprintf(stderr, "set GAL_PMCP_SCALE_FILE\n"); return 2; }
    check("absent", NULL, 0, 100u, "absent", 138u);
    check("90", S("90"), 90u, "file", 124u);
    check("80 LF", S("80\n"), 80u, "file", 110u);
    check("80 CRLF", S("80\r\n"), 80u, "file", 110u);
    check("70 (dropped)", S("70\n"), 100u, "invalid", 138u);
    check("100", S("100\n"), 100u, "file", 138u);
    check("100 CRLF", S("100\r\n"), 100u, "file", 138u);
    check("1000", S("1000\n"), 100u, "invalid", 138u);
    check("90 two LF", S("90\n\n"), 100u, "invalid", 138u);
    check("90 LF CR", S("90\n\r"), 100u, "invalid", 138u);
    check("60", S("60\n"), 100u, "invalid", 138u);
    check("85", S("85\n"), 100u, "invalid", 138u);
    check("empty", S(""), 100u, "invalid", 138u);
    check("leading blank", S(" 80\n"), 100u, "invalid", 138u);
    check("trailing blank", S("80 \n"), 100u, "invalid", 138u);
    check("two lines", S("80\n70\n"), 100u, "invalid", 138u);
    check("key=value", S("SCALE=80\n"), 100u, "invalid", 138u);
    check("binary", S("\x00\x38\x30"), 100u, "invalid", 138u);
    check("long junk", S("8000000000000000000000000000\n"), 100u, "invalid", 138u);
    /* pmcp_scale_dpi on its own */
    if (pmcp_scale_dpi(0u, 80u) == 0u && pmcp_scale_dpi(125u, 80u) == 100u && pmcp_scale_dpi(140u, 70u) == 98u
        && pmcp_scale_dpi(138u, 100u) == 138u && pmcp_scale_dpi(138u, 0u) == 138u && pmcp_scale_dpi(20000u, 80u) == 20000u) {
        printf("ok    dpi edge cases\n"); oks++;
    } else { printf("FAIL  dpi edge cases\n"); fails++; }
    /* pmcp_scale_insets: 800x480 frame */
    {
        unsigned o[4] = {0, 0, 0, 0};
        int good = pmcp_scale_insets("52,82,127,127", 800u, 480u, o) && o[0] == 52u && o[1] == 82u && o[2] == 127u && o[3] == 127u
            && pmcp_scale_insets("0,0,0,0", 800u, 480u, o) && o[0] == 0u
            && !pmcp_scale_insets("52,82,127", 800u, 480u, o) && !pmcp_scale_insets("52,82,127,127,1", 800u, 480u, o)
            && !pmcp_scale_insets("52,82,127,127x", 800u, 480u, o) && !pmcp_scale_insets(" 52,82,127,127", 800u, 480u, o)
            && !pmcp_scale_insets("-1,82,127,127", 800u, 480u, o) && !pmcp_scale_insets("240,240,0,0", 800u, 480u, o)
            && !pmcp_scale_insets("0,0,400,400", 800u, 480u, o) && !pmcp_scale_insets("", 800u, 480u, o)
            && !pmcp_scale_insets(NULL, 800u, 480u, o) && !pmcp_scale_insets("4294967295,1,0,0", 800u, 480u, o)
            && o[0] == 0u;   /* a rejected value leaves out[] alone */
        if (good) { printf("ok    insets parsing (4 numbers, fit the frame, nothing else)\n"); oks++; }
        else { printf("FAIL  insets parsing\n"); fails++; }
    }
    printf("SCALE TESTS: %d ok, %d failed\n", oks, fails);
    return fails != 0;
}
