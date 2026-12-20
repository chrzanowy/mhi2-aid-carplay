/* SPDX-License-Identifier: GPL-3.0-or-later */
/* pmcp "AID map scale": see pmcp_scale.h. No logging here; gal_hook.c logs the result (event=config.aid_scale). */
#include "pmcp_scale.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define PMCP_SCALE_FILE "/mnt/persist/pmcp/AID_SCALE_AA"

unsigned pmcp_scale_percent(const char **why)
{
    const char *path = getenv("GAL_PMCP_SCALE_FILE");
    char buf[16];
    size_t n;
    FILE *f;

    if (why != NULL) *why = "absent";
    f = fopen(path != NULL && path[0] ? path : PMCP_SCALE_FILE, "r");
    if (f == NULL) return 100u;
    n = fread(buf, 1, sizeof buf - 1, f);
    fclose(f);
    buf[n] = '\0';
    if (why != NULL) *why = "invalid";
    /* exactly one of the values, optionally followed by LF or CRLF: nothing before, after or in between */
    if (n > 0 && buf[n - 1] == '\n') buf[--n] = '\0';
    if (n > 0 && buf[n - 1] == '\r') buf[--n] = '\0';
    if (strlen(buf) != n) return 100u;   /* a NUL inside */
    if (strcmp(buf, "100") != 0 && strcmp(buf, "90") != 0 && strcmp(buf, "80") != 0)
        return 100u;
    if (why != NULL) *why = "file";
    return (unsigned)atoi(buf);
}

unsigned pmcp_scale_dpi(unsigned dpi, unsigned percent)
{
    if (dpi == 0u || percent >= 100u || percent == 0u || dpi > 10000u) return dpi;
    return (dpi * percent + 50u) / 100u;
}

int pmcp_scale_insets(const char *value, unsigned width, unsigned height, unsigned out[4])
{
    unsigned v[4];
    char tail;
    if (value == NULL || value[0] < '0' || value[0] > '9') return 0;
    if (sscanf(value, "%u,%u,%u,%u%c", &v[0], &v[1], &v[2], &v[3], &tail) != 4) return 0;
    if (v[0] > 10000u || v[1] > 10000u || v[2] > 10000u || v[3] > 10000u) return 0;
    if (v[0] + v[1] >= height || v[2] + v[3] >= width) return 0;
    out[0] = v[0]; out[1] = v[1]; out[2] = v[2]; out[3] = v[3];
    return 1;
}
