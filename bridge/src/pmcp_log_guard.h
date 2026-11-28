/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * pmcp log guard: one rule for every CarPlay-side log writer (bridge.log, events.log, sup.log, diag.log).
 *
 * The logs live in ONE directory, the log root PMCP_LOG_ROOT (default /mnt/ota/pmcp/logs, user decision
 * 2026-11-28; environment PMCP_LOG_ROOT overrides it at run time, the same for bridge, supervisor, diag log and the
 * dio_manager wrapper). /mnt/ota is the factory's eMMC QNX6 partition, mounted read-write by the factory
 * startup.sh, which also holds the factory's own logs (/mnt/ota/system/logs); the factory must always win:
 *   - the logs directory is created only if its parent directory already exists (one plain mkdir, never mkdir -p):
 *     the installer makes /mnt/ota/pmcp and restore removes it; with no /mnt/ota/pmcp (a factory unit) nothing is
 *     created or written;
 *   - no write while the file system of the log root has less than PMCP_LOG_MIN_FREE_KB (1 MB) free.
 * The answer (directory present + free space) is cached for PMCP_LOG_GUARD_MS (10 s), so a writer costs one
 * clock_gettime per line and one stat + statvfs every 10 s.
 *
 * Host tests: PMCP_LOG_FREE_KB=<n> replaces the statvfs value (simulates a full partition).
 *
 * Header-only (static functions); each writer keeps its own cache and calls it under its own lock. A failure here
 * only means "do not write"; it never reaches the video path. */
#ifndef PMCP_LOG_GUARD_H
#define PMCP_LOG_GUARD_H

#include <errno.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/types.h>
#include <time.h>

#ifndef PMCP_LOG_ROOT
#define PMCP_LOG_ROOT "/mnt/ota/pmcp/logs"
#endif
#ifndef PMCP_LOG_MIN_FREE_KB
#define PMCP_LOG_MIN_FREE_KB 1024ULL
#endif
#ifndef PMCP_LOG_GUARD_MS
#define PMCP_LOG_GUARD_MS 10000ULL
#endif

typedef struct pmcp_log_guard {
    uint64_t next_ms;   /* 0 = never checked */
    int ok;
} pmcp_log_guard;

static uint64_t pmcp_log_guard_now_ms(void)
{
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t) != 0) return 0;
    return (uint64_t)t.tv_sec * 1000ULL + (uint64_t)t.tv_nsec / 1000000ULL;
}

/* The log root: environment PMCP_LOG_ROOT, else PMCP_LOG_ROOT. */
static const char *pmcp_log_root(void)
{
    const char *v = getenv("PMCP_LOG_ROOT");
    return v != NULL && v[0] != '\0' ? v : PMCP_LOG_ROOT;
}

/* Free KB of the file system holding path (PMCP_LOG_FREE_KB overrides); -1 when unknown. */
static long long pmcp_log_free_kb(const char *path)
{
    struct statvfs v;
    const char *o = getenv("PMCP_LOG_FREE_KB");
    unsigned long long unit;
    if (o != NULL && o[0] != '\0') return atoll(o);
    if (statvfs(path, &v) != 0) return -1;
    unit = v.f_frsize ? (unsigned long long)v.f_frsize : (unsigned long long)v.f_bsize;
    return (long long)(((unsigned long long)v.f_bavail * unit) / 1024ULL);
}

/* Directory part of path into out ("" when there is none). */
static void pmcp_log_dirname(const char *path, char *out, size_t size)
{
    size_t n = strlen(path);
    while (n > 0 && path[n - 1U] != '/') --n;
    if (n > 1U) --n;               /* drop the slash, keep "/" for a file in the root */
    if (n == 0 || n >= size) { if (size) out[0] = '\0'; return; }
    memcpy(out, path, n);
    out[n] = '\0';
}

/* 1 = writing into dir is allowed now: dir exists (made with one mkdir when only it is missing) and its file system
 * has at least PMCP_LOG_MIN_FREE_KB free. Cached for PMCP_LOG_GUARD_MS. errno is kept. */
static int pmcp_log_guard_ok(pmcp_log_guard *g, const char *dir)
{
    struct stat st;
    uint64_t now = pmcp_log_guard_now_ms();
    long long free_kb;
    int saved = errno;
    if (g->next_ms != 0 && now < g->next_ms) return g->ok;
    g->next_ms = now + PMCP_LOG_GUARD_MS;
    if (now == 0) g->next_ms = 1;
    g->ok = 0;
    if (dir == NULL || dir[0] == '\0') goto out;
    if (stat(dir, &st) != 0) {
        /* one level only: the parent (/mnt/ota/pmcp, made by the installer) must already exist */
        if (mkdir(dir, 0755) != 0 && errno != EEXIST) goto out;
        if (stat(dir, &st) != 0) goto out;
    }
    if (!S_ISDIR(st.st_mode)) goto out;
    free_kb = pmcp_log_free_kb(dir);
    g->ok = free_kb >= (long long)PMCP_LOG_MIN_FREE_KB;
out:
    errno = saved;
    return g->ok;
}

#endif
