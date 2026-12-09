/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * pmcp-most-sup: MOST supervisor v1 (stage 5, passat-mhi2-carplay docs/23 "Etap 5").
 *
 * One process decides who writes the cluster map channel isoTX2 on the CarPlay side (cable and Wi-Fi) and keeps the
 * factory VW encoder (displaymanager) off the channel through its link /dev/pmcp-isoTX2 (made at every unit start by
 * the pmcp lsd.sh block; with "dm-path pmcp" the encoder opens the channel only through it).
 *
 * The takeover logic follows Tomasz's carplay_cluster_supervisor.c (MU1367 v1.5.0-e, GPL-3.0): stream ready for
 * 400 ms, OEM release (dmdt dc 72, sc 4 72), 500 ms, start the bridge (alive for 750 ms); on loss of the stream for
 * 500 ms or the bridge's exit: stop it (SIGTERM, flush(0), SIGKILL), OEM restore (dmdt dc 70 33, sc 4 70), retry
 * after 2 s. Ours on top:
 *   - Wi-Fi as a second source: MOST contract owner src=wireless + wireless.session state=start of the same gen;
 *   - the channel holder file most-src/isotx2 (holder=cp pid=<this supervisor>, O_EXCL), never over a live AA holder;
 *   - the encoder link: removed before the OEM release, made again BEFORE the OEM restore (the encoder checks its
 *     path when the HMI asks it to encode; build/displaymanager-20261120/REPORT.md);
 *   - at most 3 bridge exits in 60 s, then a 30 s pause;
 *   - the settings page switch "Navigation map on AID": while /mnt/persist/pmcp/AID_MAP_OFF exists (checked every 0.5 s)
 *     the supervisor never takes the channel, and gives it back at once when it holds it (the AID shows the factory
 *     picture); removing the file lets the next ready stream take it again, no restart;
 *   - one instance (pid file /ramdisk/pmcp-most/sup.pid), a log of at most 2 x 32 KB in the log root
 *     (PMCP_LOG_ROOT, default /mnt/ota/pmcp/logs; sup.log, sup.log.1; the shared log guard of pmcp_log_guard.h:
 *     the logs dir is made only if its parent exists, no write below 1 MB free on its file system);
 *   - a diagnostics log diag.log (2 x 32 KB, same directory and guard): every 30 s it samples the free space of
 *     /mnt/persist (the radio's settings), the log root and /ramdisk, the free system memory (QNX: stat("/proc").st_size) and the pids of dio_manager
 *     (also its pid file), mm-ipod, carplay-pairing-helper and altscreen-most-bridge (/proc/<pid>/exefile), and
 *     writes a line when a pid changes, /ramdisk has less than 1 MB free (plus its 5 largest files) or the free
 *     memory fell by more than 10 % since the last line; a summary line every 5 min;
 *   - the ring /ramdisk/carplay-alt-ring.bin made (initialised, generation 1) at start when it is missing: the Wi-Fi
 *     producer takes the owner only once the ring exists, and before this only the bridge made it, which this
 *     supervisor starts only after that owner (A247: a start without the cable never got a map);
 *   - "--boot" (the pmcp lsd.sh block at every unit start, from the verified copy $APP/bridge/pmcp-most-sup): only when
 *     the active supervisor $APP/carplay-cluster-supervisor is byte for byte this program, exec that path (the name
 *     pmcp.sh stops with slay), else exit; before A247 it started only from the dio_manager wrapper (cable).
 * It never kills displaymanager or the AA guard and never touches an isotx2 file it does not hold.
 *
 * Host tests (bridge/test/sup_test.py) set every path and the time scale through the environment (PMCP_SUP_*,
 * PMCP_DIAG_*, PMCP_LOG_FREE_KB).
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "pmcp_most_producer.h"
#include "pmcp_log_guard.h"

/* ------------------------------------------------------------------ configuration (environment for tests) */
static const char *env_or(const char *k, const char *d) { const char *v = getenv(k); return v && *v ? v : d; }

static char P_RAM[256], P_APP[256], P_SRC[256], P_DMDT[256], P_LN[256], P_LINK[256], P_DEV[256], P_FLUSH[256];
static char P_BRIDGE[300], P_DISABLED[300], P_READY[300], P_DIOPID[300], P_AAGUARD[300];
static char P_LOGDIR[300], P_LOG[320], P_LOG1[330], P_RUNDIR[300], P_SUPPID[320];
static char P_DIAG[320], P_DIAG1[330], P_PROC[256], P_MEM[256], P_PERSIST[256], P_AIDOFF[320];
static unsigned g_div = 1;   /* time divisor (tests) */
static uint64_t g_diag_period = 30000;   /* ms; PMCP_DIAG_PERIOD_MS (tests) */

static void config(void)
{
    const char *d;
    snprintf(P_RAM, sizeof(P_RAM), "%s", env_or("PMCP_SUP_RAMDISK", "/ramdisk"));
    snprintf(P_APP, sizeof(P_APP), "%s", env_or("PMCP_SUP_APP", "/mnt/app/carplaymaps"));
    snprintf(P_SRC, sizeof(P_SRC), "%s", pmcp_most_src_dir());
    snprintf(P_DMDT, sizeof(P_DMDT), "%s", env_or("PMCP_SUP_DMDT", "/eso/bin/apps/dmdt"));
    snprintf(P_LN, sizeof(P_LN), "%s", env_or("PMCP_SUP_LN", "/bin/ln"));
    snprintf(P_LINK, sizeof(P_LINK), "%s", env_or("PMCP_SUP_LINK", "/dev/pmcp-isoTX2"));
    snprintf(P_DEV, sizeof(P_DEV), "%s", env_or("PMCP_SUP_DEV", "/dev/mlb/isoTX2"));
    snprintf(P_FLUSH, sizeof(P_FLUSH), "%s", env_or("PMCP_SUP_FLUSH", "/dev/mlb/debug/isoTX2"));
    snprintf(P_BRIDGE, sizeof(P_BRIDGE), "%s/altscreen-most-bridge", P_APP);
    snprintf(P_DISABLED, sizeof(P_DISABLED), "%s/stock_first/DISABLED", P_APP);
    snprintf(P_READY, sizeof(P_READY), "%s/carplay-altstream.ready", P_RAM);
    snprintf(P_DIOPID, sizeof(P_DIOPID), "%s/carplay-dio-manager.pid", P_RAM);
    snprintf(P_AAGUARD, sizeof(P_AAGUARD), "%s/pmcp-aa-guard.pid", env_or("PMCP_AA_RUNDIR", P_RAM));
    snprintf(P_LOGDIR, sizeof(P_LOGDIR), "%s", env_or("PMCP_SUP_LOGDIR", pmcp_log_root()));
    snprintf(P_LOG, sizeof(P_LOG), "%s/sup.log", P_LOGDIR);
    snprintf(P_LOG1, sizeof(P_LOG1), "%s/sup.log.1", P_LOGDIR);
    snprintf(P_DIAG, sizeof(P_DIAG), "%s/diag.log", P_LOGDIR);
    snprintf(P_DIAG1, sizeof(P_DIAG1), "%s/diag.log.1", P_LOGDIR);
    snprintf(P_RUNDIR, sizeof(P_RUNDIR), "%s/pmcp-most", P_RAM);   /* the pid file only: IPC, not a log */
    snprintf(P_SUPPID, sizeof(P_SUPPID), "%s/sup.pid", P_RUNDIR);
    snprintf(P_PROC, sizeof(P_PROC), "%s", env_or("PMCP_DIAG_PROC", "/proc"));
    snprintf(P_MEM, sizeof(P_MEM), "%s", env_or("PMCP_DIAG_MEM", "/proc"));
    snprintf(P_PERSIST, sizeof(P_PERSIST), "%s", env_or("PMCP_DIAG_PERSIST", "/mnt/persist"));
    snprintf(P_AIDOFF, sizeof(P_AIDOFF), "%s/pmcp/AID_MAP_OFF", env_or("PMCP_SUP_PERSIST", "/mnt/persist"));
    d = getenv("PMCP_SUP_TIME_DIV");
    g_div = d && atoi(d) > 0 ? (unsigned)atoi(d) : 1U;
    d = getenv("PMCP_DIAG_PERIOD_MS");
    if (d && atoi(d) > 0) g_diag_period = (uint64_t)atoi(d);
}

#define MS(x) ((uint64_t)(x) / g_div)
#define POLL_MS          100
#define READY_STABLE_MS  400
#define RELEASE_WAIT_MS  500
#define START_ALIVE_MS   750
#define GRACE_MS         500
#define RESTORE_WAIT_MS  250
#define RETRY_MS         2000
#define EXITS_WINDOW_MS  60000
#define EXITS_MAX        3
#define BACKOFF_MS       30000
#define AIDOFF_CHECK_MS  500     /* the settings page switch AID_MAP_OFF: read at most this often */
#ifndef LOG_LIMIT
#define LOG_LIMIT        32768   /* per file, one .1 copy: sup.log and diag.log 2 x 32 KB each */
#endif

/* ------------------------------------------------------------------ logs (2 x 32 KB each, log guard) */
static pmcp_log_guard g_guard;   /* sup.log and diag.log share the directory */

/* Appends one whole line (rotating to path1 first when it would pass LOG_LIMIT); nothing when the guard says no.
 * Errors are ignored. */
static void log_append(const char *path, const char *path1, const char *line, size_t n)
{
    struct stat st;
    int fd;
    if (!pmcp_log_guard_ok(&g_guard, P_LOGDIR)) return;
    if (stat(path, &st) == 0 && st.st_size > 0 && (uint64_t)st.st_size + n > LOG_LIMIT) rename(path, path1);
    fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd >= 0) { (void)!write(fd, line, n); close(fd); }
}

static void vlog_to(const char *path, const char *path1, const char *fmt, va_list ap)
{
    char line[512];
    int n;
    n = snprintf(line, sizeof(line), "up_ms=%llu ", (unsigned long long)pmcp_now_ms());
    if (n > 0 && n < (int)sizeof(line)) vsnprintf(line + n, sizeof(line) - (size_t)n, fmt, ap);
    n = (int)strlen(line);
    if (n < (int)sizeof(line) - 1) { line[n++] = '\n'; line[n] = 0; }
    log_append(path, path1, line, (size_t)n);
}

static void sup_log(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    vlog_to(P_LOG, P_LOG1, fmt, ap);
    va_end(ap);
}

static void diag_log(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    vlog_to(P_DIAG, P_DIAG1, fmt, ap);
    va_end(ap);
}

/* ------------------------------------------------------------------ small helpers */
static volatile sig_atomic_t g_stop = 0;
static void on_signal(int s) { (void)s; g_stop = 1; }

static long read_pid(const char *path)
{
    char buf[64];
    long v;
    char *end;
    if (pmcp_read_line(path, buf, sizeof(buf)) < 0) return 0;
    errno = 0;
    v = strtol(buf, &end, 10);
    return errno || end == buf || v <= 1 ? 0 : v;
}

static int alive(long pid) { return pid > 1 && pmcp_pid_alive((unsigned long)pid); }

/* run a program and wait; returns its exit status or -1 */
static int run_wait(char *const argv[])
{
    pid_t c = fork();
    int st;
    if (c < 0) return -1;
    if (c == 0) {
        int fd = open("/dev/null", O_RDWR);
        if (fd >= 0) { dup2(fd, 0); dup2(fd, 1); dup2(fd, 2); if (fd > 2) close(fd); }
        execv(argv[0], argv);
        _exit(127);
    }
    while (waitpid(c, &st, 0) < 0) if (errno != EINTR) return -1;
    return WIFEXITED(st) ? WEXITSTATUS(st) : -1;
}

/* ------------------------------------------------------------------ inputs */
/* wired: core.so's ready marker and a live dio_manager (as mathsls's supervisor) */
static int wired_ready(void)
{
    long dio = read_pid(P_DIOPID);
    int marker = access(P_READY, F_OK) == 0;
    if (marker && !alive(dio)) {
        if (unlink(P_READY) == 0) sup_log("stale-ready-cleared dio_pid=%ld", dio);
        return 0;
    }
    return marker;
}

/* Wi-Fi: owner src=wireless, live, with wireless.session state=start of the same gen */
static int wireless_ready(void)
{
    pmcp_owner o;
    pmcp_session s;
    if (pmcp_owner_read(P_SRC, &o) != 0 || strcmp(o.src, "wireless") != 0 || !alive((long)o.pid)) return 0;
    if (pmcp_session_read(P_SRC, "wireless", &s) != 0) return 0;
    return s.start && s.gen == o.gen;
}

/* a live Android Auto holder of the channel (the bridge's own mirror of AA's busy check) */
static long aa_holder(void)
{
    char path[320], buf[256], v[32];
    long g = read_pid(P_AAGUARD);
    if (alive(g)) return g;
    snprintf(path, sizeof(path), "%s/isotx2", P_SRC);
    if (pmcp_read_line(path, buf, sizeof(buf)) >= 0 && pmcp_kv_get(buf, "holder", v, sizeof(v)) == 0 && !strcmp(v, "aa")
        && pmcp_kv_get(buf, "pid", v, sizeof(v)) == 0 && alive(atol(v)))
        return atol(v);
    return 0;
}

/* ------------------------------------------------------------------ channel holder file most-src/isotx2 */
static int holder_take(void)
{
    char path[320], tmp[340], line[160], buf[256], v[32];
    int fd, tries;
    snprintf(path, sizeof(path), "%s/isotx2", P_SRC);
    snprintf(tmp, sizeof(tmp), "%s/isotx2.tmp.%ld", P_SRC, (long)getpid());
    snprintf(line, sizeof(line), "v=1 holder=cp pid=%ld since_ms=%llu\n", (long)getpid(),
             (unsigned long long)pmcp_now_ms());
    mkdir(P_SRC, 0755);
    for (tries = 0; tries < 2; tries++) {
        unlink(tmp);
        fd = open(tmp, O_WRONLY | O_CREAT | O_EXCL, 0644);
        if (fd < 0) return -1;
        if (write(fd, line, strlen(line)) != (ssize_t)strlen(line)) { close(fd); unlink(tmp); return -1; }
        close(fd);
        if (link(tmp, path) == 0) { unlink(tmp); return 0; }
        unlink(tmp);
        if (errno != EEXIST) return -1;
        /* a dead holder may be cleared, only after reading the same pid again */
        if (pmcp_read_line(path, buf, sizeof(buf)) < 0 || pmcp_kv_get(buf, "pid", v, sizeof(v)) != 0) return -1;
        if (alive(atol(v))) { errno = EBUSY; return -1; }
        {
            char again[256], v2[32];
            if (pmcp_read_line(path, again, sizeof(again)) < 0 || pmcp_kv_get(again, "pid", v2, sizeof(v2)) != 0
                || strcmp(v, v2) != 0)
                return -1;
        }
        unlink(path);
        sup_log("isotx2-dead-holder-cleared pid=%s", v);
    }
    return -1;
}

static void holder_release(void)
{
    char path[320], buf[256], v[32];
    snprintf(path, sizeof(path), "%s/isotx2", P_SRC);
    if (pmcp_read_line(path, buf, sizeof(buf)) >= 0 && pmcp_kv_get(buf, "holder", v, sizeof(v)) == 0 && !strcmp(v, "cp")
        && pmcp_kv_get(buf, "pid", v, sizeof(v)) == 0 && atol(v) == (long)getpid())
        unlink(path);
}

/* ------------------------------------------------------------------ encoder link and OEM MOST */
static void link_drop(void)
{
    if (unlink(P_LINK) == 0) sup_log("dm-link-dropped");
    else if (errno != ENOENT) sup_log("dm-link-drop-failed errno=%d", errno);
}

static void link_make(void)
{
    struct stat st;
    char *argv[] = { P_LN, "-Ps", P_DEV, P_LINK, NULL };
    int r;
    if (lstat(P_LINK, &st) == 0) return;
    /* MU1161 has no /proc/boot/ln (car 2026-11-22: status=127); without ln the giveback goes on, logged once per try */
    if (access(P_LN, X_OK) != 0) { sup_log("dm-link-make-failed no-ln path=%s errno=%d", P_LN, errno); return; }
    r = run_wait(argv);
    sup_log("dm-link-made status=%d", r);
}

static int oem_release(void)
{
    char *dc[] = { P_DMDT, "dc", "72", NULL };
    char *sc[] = { P_DMDT, "sc", "4", "72", NULL };
    int a = run_wait(dc), b = run_wait(sc);
    sup_log("oem-most-release dc=%d sc=%d", a, b);
    return a == 0 && b == 0 ? 0 : -1;
}

static int oem_restore(void)
{
    char *dc[] = { P_DMDT, "dc", "70", "33", NULL };
    char *sc[] = { P_DMDT, "sc", "4", "70", NULL };
    int a = run_wait(dc), b = run_wait(sc);
    sup_log("oem-most-restore dc=%d sc=%d", a, b);
    return a == 0 && b == 0 ? 0 : -1;
}

/* ------------------------------------------------------------------ the bridge */
static pid_t g_bridge = -1;

static int bridge_start(void)
{
    pid_t c;
    int i, st;
    c = fork();
    if (c < 0) return -1;
    if (c == 0) {
        int fd = open("/dev/null", O_RDWR);
        if (fd >= 0) { dup2(fd, 0); dup2(fd, 1); dup2(fd, 2); if (fd > 2) close(fd); }
        unsetenv("LD_PRELOAD");
        execl(P_BRIDGE, P_BRIDGE, (char *)NULL);
        _exit(127);
    }
    for (i = 0; i < 15; i++) {
        pmcp_sleep_ms((unsigned)MS(START_ALIVE_MS / 15));
        if (waitpid(c, &st, WNOHANG) == c) { sup_log("bridge-start-failed pid=%ld status=%d", (long)c, st); return -1; }
    }
    g_bridge = c;
    sup_log("bridge-started pid=%ld", (long)c);
    return 0;
}

static int bridge_wait(unsigned tenths)
{
    int st;
    unsigned i;
    for (i = 0; i < tenths; i++) {
        if (waitpid(g_bridge, &st, WNOHANG) == g_bridge) return 1;
        pmcp_sleep_ms((unsigned)MS(100));
    }
    return 0;
}

static void bridge_stop(void)
{
    if (g_bridge <= 0) return;
    kill(g_bridge, SIGTERM);
    if (bridge_wait(10)) { sup_log("bridge-stopped"); g_bridge = -1; return; }
    {
        int fd = open(P_FLUSH, O_WRONLY | O_NONBLOCK);
        if (fd >= 0) { (void)!write(fd, "flush(0)\n", 9); close(fd); }
    }
    if (bridge_wait(40)) { sup_log("bridge-stopped-after-flush"); g_bridge = -1; return; }
    kill(g_bridge, SIGKILL);
    waitpid(g_bridge, NULL, 0);
    sup_log("bridge-killed");
    g_bridge = -1;
}

/* ------------------------------------------------------------------ takeover and giveback */
static int takeover(void)
{
    if (holder_take() != 0) { sup_log("takeover-busy errno=%d", errno); return -1; }
    link_drop();
    if (oem_release() != 0) { link_make(); oem_restore(); holder_release(); return -1; }
    pmcp_sleep_ms((unsigned)MS(RELEASE_WAIT_MS));
    if (bridge_start() != 0) { link_make(); oem_restore(); holder_release(); return -1; }
    return 0;
}

static void giveback(const char *why)
{
    sup_log("giveback reason=%s", why);
    bridge_stop();
    link_make();   /* before the restore: the encoder checks its path when the HMI asks it to encode */
    pmcp_sleep_ms((unsigned)MS(RESTORE_WAIT_MS));
    oem_restore();
    holder_release();
}

/* ------------------------------------------------------------------ ring (A247) */
/* Make the ring when there is none (create=1 initialises the header, generation 1). The bridge initialises it again
   and bumps the generation at its start, so a producer resends its avcC; an existing file is never touched here. */
static void ring_ensure(void)
{
    pmcp_ring_map m;
    const char *path = pmcp_most_ring_path();
    int r;
    if (access(path, F_OK) == 0) return;
    r = pmcp_ring_open(&m, path, 1);
    if (r != PMCP_OK) { sup_log("ring-create-failed r=%d errno=%d", r, errno); return; }
    pmcp_ring_close(&m);
    chmod(path, 0666);   /* as the bridge makes it (core.so in dio_manager writes it too) */
    sup_log("ring-created path=%s", path);
}

/* ------------------------------------------------------------------ --boot (A247) */
/* 1 = same size and bytes */
static int same_file(const char *a, const char *b)
{
    char x[4096], y[4096];
    int fa = open(a, O_RDONLY), fb = open(b, O_RDONLY), same = fa >= 0 && fb >= 0;
    struct stat sa, sb;
    if (same && (fstat(fa, &sa) != 0 || fstat(fb, &sb) != 0 || sa.st_size != sb.st_size)) same = 0;
    while (same) {
        ssize_t na = read(fa, x, sizeof(x)), nb;
        if (na < 0) { same = 0; break; }
        nb = read(fb, y, (size_t)na > 0 ? (size_t)na : 1);
        if (na == 0) { same = nb == 0; break; }
        if (nb != na || memcmp(x, y, (size_t)na) != 0) same = 0;
    }
    if (fa >= 0) close(fa);
    if (fb >= 0) close(fb);
    return same;
}

static int boot_start(const char *self)
{
    char active[320];
    char *argv[2];
    snprintf(active, sizeof(active), "%s/carplay-cluster-supervisor", P_APP);
    if (access(P_DISABLED, F_OK) == 0) { sup_log("boot-skip disabled"); return 0; }
    if (!same_file(self, active)) { sup_log("boot-skip active-supervisor-not-pmcp path=%s", active); return 0; }
    argv[0] = active; argv[1] = NULL;
    execv(active, argv);
    sup_log("boot-exec-failed errno=%d", errno);
    return 1;
}

/* ------------------------------------------------------------------ diagnostics (diag.log) */
#define DIAG_SUMMARY_EVERY 10      /* samples: one summary line every 5 min at the 30 s period */
#define DIAG_RAMDISK_LOW_KB 1024
#define DIAG_TOP 5
#define DIAG_NPROC 4
static const char *const DIAG_NAMES[DIAG_NPROC] = {
    "dio_manager", "mm-ipod", "carplay-pairing-helper", "altscreen-most-bridge"
};

typedef struct diag_sample {
    long pid[DIAG_NPROC];      /* lowest pid running that program, 0 = none */
    unsigned count[DIAG_NPROC];
    long dio_file;             /* /ramdisk/carplay-dio-manager.pid, 0 = none */
    long long persist_kb, log_kb, ram_kb, mem_kb;   /* -1 = unknown */
} diag_sample;

static uint64_t g_diag_next;
static unsigned g_diag_samples;
static int g_diag_have;
static diag_sample g_diag_prev, g_diag_line;   /* previous sample, sample of the last line written */

static long long fs_free_kb(const char *path, const char *override)
{
    struct statvfs v;
    const char *o = getenv(override);
    unsigned long long unit;
    if (o && *o) return atoll(o);
    if (statvfs(path, &v) != 0) return -1;
    unit = v.f_frsize ? (unsigned long long)v.f_frsize : (unsigned long long)v.f_bsize;
    return (long long)(((unsigned long long)v.f_bavail * unit) / 1024ULL);
}

/* program name match: "dio_manager" also matches "dio_manager.real" (the wrapper's exec target) */
static int diag_match(const char *base, const char *name)
{
    size_t n = strlen(name);
    return strncmp(base, name, n) == 0 && (base[n] == '\0' || base[n] == '.');
}

/* One pass over <proc>/<pid>/exefile (QNX procfs: the executable's path). */
static void diag_scan(diag_sample *s)
{
    DIR *d = opendir(P_PROC);
    struct dirent *e;
    if (!d) return;
    while ((e = readdir(d)) != NULL) {
        char path[sizeof(P_PROC) + 64], buf[256];
        const char *p, *base;
        long pid;
        int fd, i;
        ssize_t n;
        for (p = e->d_name; *p >= '0' && *p <= '9'; p++) {}
        if (*p != '\0' || p == e->d_name) continue;
        pid = atol(e->d_name);
        snprintf(path, sizeof(path), "%s/%s/exefile", P_PROC, e->d_name);
        fd = open(path, O_RDONLY);
        if (fd < 0) continue;
        n = read(fd, buf, sizeof(buf) - 1);
        close(fd);
        if (n <= 0) continue;
        buf[n] = '\0';
        buf[strcspn(buf, "\n")] = '\0';
        base = strrchr(buf, '/');
        base = base ? base + 1 : buf;
        for (i = 0; i < DIAG_NPROC; i++) {
            if (!diag_match(base, DIAG_NAMES[i])) continue;
            s->count[i]++;
            if (s->pid[i] == 0 || pid < s->pid[i]) s->pid[i] = pid;
        }
    }
    closedir(d);
}

static void diag_sample_now(diag_sample *s)
{
    struct stat st;
    memset(s, 0, sizeof(*s));
    s->persist_kb = fs_free_kb(P_PERSIST, "PMCP_LOG_FREE_KB");
    s->log_kb = pmcp_log_free_kb(P_LOGDIR);
    s->ram_kb = fs_free_kb(P_RAM, "PMCP_DIAG_RAMDISK_FREE_KB");
    s->mem_kb = stat(P_MEM, &st) == 0 ? (long long)st.st_size / 1024 : -1;
    s->dio_file = read_pid(P_DIOPID);
    diag_scan(s);
}

/* " name=pid" (xN when more than one runs) for every program, into out */
static void diag_pids(const diag_sample *s, char *out, size_t size)
{
    size_t n = 0;
    int i;
    out[0] = '\0';
    for (i = 0; i < DIAG_NPROC && n < size; i++) {
        int w = s->count[i] > 1 ? snprintf(out + n, size - n, " %s=%ldx%u", DIAG_NAMES[i], s->pid[i], s->count[i])
                                : snprintf(out + n, size - n, " %s=%ld", DIAG_NAMES[i], s->pid[i]);
        if (w < 0) break;
        n += (size_t)w;
    }
}

/* The DIAG_TOP largest regular files in /ramdisk and its subdirectories (one level), as name:KB. */
static void diag_ramdisk_top(char *out, size_t size)
{
    char names[DIAG_TOP][96];
    long long sizes[DIAG_TOP];
    char dirs[16][96];
    int ndirs = 1, di, i, j;
    size_t n = 0;
    for (i = 0; i < DIAG_TOP; i++) { sizes[i] = -1; names[i][0] = '\0'; }
    dirs[0][0] = '\0';
    for (di = 0; di < ndirs; di++) {
        char dpath[sizeof(P_RAM) + 100];
        DIR *d;
        struct dirent *e;
        snprintf(dpath, sizeof(dpath), "%s%s%s", P_RAM, dirs[di][0] ? "/" : "", dirs[di]);
        d = opendir(dpath);
        if (!d) continue;
        while ((e = readdir(d)) != NULL) {
            char path[sizeof(dpath) + 260], rel[96];
            struct stat st;
            if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..")) continue;
            snprintf(path, sizeof(path), "%s/%s", dpath, e->d_name);
            if (lstat(path, &st) != 0) continue;
            snprintf(rel, sizeof(rel), "%s%s%s", dirs[di], dirs[di][0] ? "/" : "", e->d_name);
            if (S_ISDIR(st.st_mode)) {
                if (di == 0 && ndirs < 16) snprintf(dirs[ndirs++], sizeof(dirs[0]), "%s", rel);
                continue;
            }
            if (!S_ISREG(st.st_mode)) continue;
            for (i = 0; i < DIAG_TOP && sizes[i] >= (long long)st.st_size; i++) {}
            if (i == DIAG_TOP) continue;
            for (j = DIAG_TOP - 1; j > i; j--) {
                sizes[j] = sizes[j - 1];
                memcpy(names[j], names[j - 1], sizeof(names[0]));
            }
            sizes[i] = (long long)st.st_size;
            snprintf(names[i], sizeof(names[0]), "%s", rel);
        }
        closedir(d);
    }
    out[0] = '\0';
    for (i = 0; i < DIAG_TOP && sizes[i] >= 0 && n < size; i++) {
        int w = snprintf(out + n, size - n, "%s%s:%lld", i ? "," : "", names[i], (sizes[i] + 1023) / 1024);
        if (w < 0) break;
        n += (size_t)w;
    }
}

/* Called from the main loop; samples at most every g_diag_period (30 s). */
static void diag_tick(uint64_t now)
{
    diag_sample cur;
    char reason[64], pids[200], changes[200], top[400];
    size_t cn = 0;
    int i, low, drop, summary, changed = 0;
    if (g_diag_have && now < g_diag_next) return;
    g_diag_next = now + g_diag_period;
    diag_sample_now(&cur);
    changes[0] = '\0';
    if (g_diag_have) {
        for (i = 0; i <= DIAG_NPROC; i++) {
            long a = i < DIAG_NPROC ? g_diag_prev.pid[i] : g_diag_prev.dio_file;
            long b = i < DIAG_NPROC ? cur.pid[i] : cur.dio_file;
            int w;
            if (a == b) continue;
            changed = 1;
            if (cn >= sizeof(changes)) continue;
            w = snprintf(changes + cn, sizeof(changes) - cn, "%s%s:%ld->%ld", cn ? "," : "",
                         i < DIAG_NPROC ? DIAG_NAMES[i] : "dio_pidfile", a, b);
            if (w > 0) cn += (size_t)w;
        }
    }
    low = cur.ram_kb >= 0 && cur.ram_kb < DIAG_RAMDISK_LOW_KB;
    drop = g_diag_have && g_diag_line.mem_kb > 0 && cur.mem_kb >= 0 && cur.mem_kb * 10 < g_diag_line.mem_kb * 9;
    summary = g_diag_have && ++g_diag_samples % DIAG_SUMMARY_EVERY == 0;
    snprintf(reason, sizeof(reason), "%s%s%s%s%s", !g_diag_have ? ",start" : "", changed ? ",pid-change" : "",
             low ? ",ramdisk-low" : "", drop ? ",mem-drop" : "", summary ? ",summary" : "");
    g_diag_prev = cur;
    g_diag_have = 1;
    if (reason[0] == '\0') return;
    diag_pids(&cur, pids, sizeof(pids));
    diag_log("diag reason=%s persist_free_kb=%lld log_free_kb=%lld ramdisk_free_kb=%lld mem_free_kb=%lld%s "
             "dio_pidfile=%ld%s%s", reason + 1, cur.persist_kb, cur.log_kb, cur.ram_kb, cur.mem_kb, pids, cur.dio_file, changed ? " changes=" : "",
             changes);
    g_diag_line = cur;
    if (low) {
        diag_ramdisk_top(top, sizeof(top));
        diag_log("diag ramdisk-top files=%s", top[0] ? top : "none");
    }
}

/* ------------------------------------------------------------------ one instance */
static int lock_take(void)
{
    char line[32];
    int fd, tries;
    mkdir(P_RUNDIR, 0755);
    snprintf(line, sizeof(line), "%ld\n", (long)getpid());
    for (tries = 0; tries < 2; tries++) {
        fd = open(P_SUPPID, O_WRONLY | O_CREAT | O_EXCL, 0644);
        if (fd >= 0) { (void)!write(fd, line, strlen(line)); close(fd); return 0; }
        if (errno != EEXIST) return -1;
        if (alive(read_pid(P_SUPPID))) return -1;
        unlink(P_SUPPID);
    }
    return -1;
}

int main(int argc, char **argv)
{
    int active = 0;
    uint64_t ready_since = 0, missing_since = 0, next_try = 0;
    uint64_t exits[EXITS_MAX];
    unsigned nexit = 0;
    int aa_logged = 0;
    int aid_off;
    uint64_t aid_check = 0;

    config();
    if (argc == 2 && strcmp(argv[1], "--boot") == 0) return boot_start(argv[0]);
    if (lock_take() != 0) { sup_log("already-running"); return 0; }
    signal(SIGINT, on_signal);
    signal(SIGTERM, on_signal);
    signal(SIGHUP, on_signal);
    signal(SIGPIPE, SIG_IGN);
    sup_log("supervisor-started pid=%ld", (long)getpid());
    ring_ensure();
    memset(exits, 0, sizeof(exits));
    aid_off = access(P_AIDOFF, F_OK) == 0;
    if (aid_off) sup_log("aid-map-off");

    while (!g_stop) {
        uint64_t now = pmcp_now_ms();
        int wired = wired_ready(), wifi = wireless_ready(), want;
        long aa = aa_holder();

        if (access(P_DISABLED, F_OK) == 0) { sup_log("disabled"); break; }
        if (now >= aid_check) {
            int off = access(P_AIDOFF, F_OK) == 0;
            aid_check = now + MS(AIDOFF_CHECK_MS);
            if (off != aid_off) { aid_off = off; sup_log(off ? "aid-map-off" : "aid-map-on"); }
        }
        want = (wired || wifi) && !aid_off;
        if (active && aid_off) {
            giveback("aid-map-off");
            active = 0; ready_since = 0; missing_since = 0;
            sup_log("state-oem-active");
            continue;
        }
        if (!active) {
            if (want && !aa) {
                if (!ready_since) ready_since = now;
                if (now >= next_try && now - ready_since >= MS(READY_STABLE_MS)) {
                    if (takeover() == 0) {
                        active = 1; missing_since = 0;
                        sup_log("state-cp-active source=%s", wired ? "wired" : "wireless");
                    } else {
                        next_try = now + MS(RETRY_MS); ready_since = 0;
                        sup_log("takeover-failed");
                    }
                }
            } else {
                ready_since = 0;
                if (want && aa && !aa_logged) { sup_log("wait-aa-holder pid=%ld", aa); aa_logged = 1; }
                if (!aa) aa_logged = 0;
            }
        } else {
            int st;
            if (waitpid(g_bridge, &st, WNOHANG) == g_bridge) {
                sup_log("bridge-exited pid=%ld status=%d", (long)g_bridge, st);
                g_bridge = -1;
                giveback("bridge-exited");
                active = 0; ready_since = 0; next_try = now + MS(RETRY_MS);
                exits[nexit % EXITS_MAX] = now; nexit++;
                if (nexit >= EXITS_MAX && now - exits[nexit % EXITS_MAX] <= MS(EXITS_WINDOW_MS)) {
                    next_try = now + MS(BACKOFF_MS);
                    sup_log("bridge-backoff exits=%u", EXITS_MAX);
                }
                continue;
            }
            if (!want) {
                if (!missing_since) missing_since = now;
                if (now - missing_since >= MS(GRACE_MS)) {
                    giveback("stream-timeout");
                    active = 0; ready_since = 0; next_try = now + MS(RETRY_MS);
                    sup_log("state-oem-active");
                }
            } else {
                missing_since = 0;
            }
        }
        diag_tick(pmcp_now_ms());
        pmcp_sleep_ms((unsigned)MS(POLL_MS) ? (unsigned)MS(POLL_MS) : 1U);
    }
    if (active) giveback(g_stop ? "signal" : "disabled");
    unlink(P_SUPPID);
    sup_log("supervisor-stopped");
    return 0;
}
