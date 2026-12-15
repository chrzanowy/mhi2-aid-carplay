/* SPDX-License-Identifier: GPL-3.0-or-later */
/* pmcp-teardown.so: preload for the factory dio_manager on MU1161 (QNX 6.5, armv7), loaded FIRST, before core.so.
 * The thin interposition layer around td_core.c (see td_core.h for the why):
 *  - listen() and accept() called from core.so: the returned socket is recorded (the caller is recognised by
 *    dladdr() on the return address, basename of the object "core.so"); calls from anywhere else pass straight on;
 *  - close() from anywhere: a recorded fd leaves the table under the lock before the real close (empty table: no
 *    lock, no allocation, only one load and one indirect call);
 *  - AirPlayReceiverSessionTearDown(): the next definition (core.so's, which calls libairplay's) first, then on a
 *    final teardown shutdown(fd, SHUT_RDWR) on every recorded socket, one log line per call.
 * This library must not define AirPlayReceiverSessionSetup: core.so's must stay the one the process uses.
 * Off switch: the file /mnt/persist/pmcp/TEARDOWN_SHIM_OFF at the first listen/accept/teardown = pass-through only.
 * Log: /mnt/ota/pmcp/logs/dio-teardown.log (16 KB + .1), only when that directory already exists.
 * Tests: PMCP_TEARDOWN_OFF_FILE and PMCP_TEARDOWN_LOG_DIR override the two paths. */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE 1           /* RTLD_NEXT and Dl_info on Linux (host interposition test) */
#endif
#include "td_core.h"

#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#define EXPORT __attribute__((visibility("default")))
#define TD_OFF_FILE "/mnt/persist/pmcp/TEARDOWN_SHIM_OFF"
#define TD_LOG_DIR "/mnt/ota/pmcp/logs"
#define TD_LOG_NAME "dio-teardown.log"
#define TD_WAKE_WAIT_MS 200     /* wake_listener: at most this long for the loopback connect to complete */

typedef int (*listen_t)(int, int);
typedef int (*accept_t)(int, struct sockaddr *, socklen_t *);
typedef int (*close_t)(int);
typedef int (*shutdown_t)(int, int);

/* Zero-initialised table: usable before any constructor runs (close() may come very early). */
static struct td_table g_t = { PTHREAD_MUTEX_INITIALIZER, 0, 0, { { 0, 0, 0 } } };
static pthread_once_t g_once = PTHREAD_ONCE_INIT;
static int g_enabled;
static char g_log_dir[192];

static void *volatile p_listen, *volatile p_accept, *volatile p_close, *volatile p_teardown;
static void *volatile p_shutdown, *volatile p_socket, *volatile p_connect, *volatile p_getsockname, *volatile p_getsockopt;

/* The socket functions live in libsocket on QNX: they are all looked up with dlsym (dio_manager has libsocket
 * loaded), so the only NEEDED entry is libc. Lazy, lock-free lookup: concurrent first calls store the same value.
 * RTLD_NEXT only for the symbols this library defines itself (RTLD_DEFAULT would find our own definition and recurse). */
static void *sym(void *volatile *slot, const char *name, int next_only)
{
    void *p = *slot;
    if (p == NULL) {
        p = dlsym(RTLD_NEXT, name);
        if (p == NULL && !next_only)
            p = dlsym(RTLD_DEFAULT, name);
        if (p != NULL)
            *slot = p;
    }
    return p;
}

static int real_close(int fd)
{
    close_t f = (close_t)sym(&p_close, "close", 1);
    if (f == NULL) {
        errno = ENOSYS;
        return -1;
    }
    return f(fd);
}

static int real_shutdown(int fd, int how)
{
    shutdown_t f = (shutdown_t)sym(&p_shutdown, "shutdown", 0);
    if (f == NULL) {
        errno = ENOSYS;
        return -1;
    }
    return f(fd, how);
}

/* The loopback fallback for listeners (td_listener_addr / td_wake_addr in td_core.c) with the real socket functions. */
static void sock_ops(struct td_sock *so)
{
    so->socket_fn = (int (*)(int, int, int))sym(&p_socket, "socket", 0);
    so->connect_fn = (int (*)(int, const struct sockaddr *, socklen_t))sym(&p_connect, "connect", 0);
    so->getsockname_fn = (int (*)(int, struct sockaddr *, socklen_t *))sym(&p_getsockname, "getsockname", 0);
    so->getsockopt_fn = (int (*)(int, int, int, void *, socklen_t *))sym(&p_getsockopt, "getsockopt", 0);
    so->close_fn = real_close;
}

static int listener_addr(int lfd, struct sockaddr_storage *ss, socklen_t *len)
{
    struct td_sock so;
    sock_ops(&so);
    return td_listener_addr(&so, lfd, ss, len);
}

static int wake_addr(const struct sockaddr_storage *ss, socklen_t len)
{
    struct td_sock so;
    sock_ops(&so);
    return td_wake_addr(&so, ss, len, TD_WAKE_WAIT_MS);
}

static const struct td_ops g_ops = { real_shutdown, listener_addr, wake_addr };

/* fork(): the child starts with a fresh table lock (td_after_fork_child) */
static void fork_child(void)
{
    td_after_fork_child(&g_t);
}

__attribute__((constructor)) static void td_ctor(void)
{
    pthread_atfork(NULL, NULL, fork_child);
}

static void init_once(void)
{
    const char *off = getenv("PMCP_TEARDOWN_OFF_FILE");
    const char *dir = getenv("PMCP_TEARDOWN_LOG_DIR");
    g_enabled = access(off && *off ? off : TD_OFF_FILE, F_OK) != 0;
    snprintf(g_log_dir, sizeof g_log_dir, "%s", dir && *dir ? dir : TD_LOG_DIR);
}

static int enabled(void)
{
    pthread_once(&g_once, init_once);
    return g_enabled;
}

static int from_core(void *ra)
{
    Dl_info info;
    memset(&info, 0, sizeof info);
    return ra != NULL && dladdr(ra, &info) != 0 && td_is_core_path(info.dli_fname);
}

EXPORT int listen(int fd, int backlog)
{
    void *ra = __builtin_return_address(0);
    listen_t f = (listen_t)sym(&p_listen, "listen", 1);
    int rc, saved;
    if (f == NULL) {
        errno = ENOSYS;
        return -1;
    }
    rc = f(fd, backlog);
    if (rc == 0) {
        saved = errno;
        if (enabled() && from_core(ra))
            td_track(&g_t, fd, TD_LISTEN);
        errno = saved;
    }
    return rc;
}

EXPORT int accept(int fd, struct sockaddr *addr, socklen_t *len)
{
    void *ra = __builtin_return_address(0);
    accept_t f = (accept_t)sym(&p_accept, "accept", 1);
    int rc, saved;
    if (f == NULL) {
        errno = ENOSYS;
        return -1;
    }
    rc = f(fd, addr, len);
    if (rc >= 0) {
        saved = errno;
        if (enabled() && from_core(ra))
            td_track(&g_t, rc, TD_CONN);
        errno = saved;
    }
    return rc;
}

EXPORT int close(int fd)
{
    return td_close(&g_t, fd, real_close);
}

static void log_teardown(const struct td_result *r)
{
    char stamp[48], line[256];
    struct timespec ts;
    struct tm tm;
    time_t t;
    int saved = errno;
    stamp[0] = 0;
    if (clock_gettime(CLOCK_REALTIME, &ts) == 0) {
        t = ts.tv_sec;
        if (localtime_r(&t, &tm) != NULL && strftime(stamp, sizeof stamp - 8, "%Y-%m-%d %H:%M:%S", &tm) > 0) {
            size_t n = strlen(stamp);
            snprintf(stamp + n, sizeof stamp - n, ".%03ld", (long)(ts.tv_nsec / 1000000));
        }
    }
    if (td_format_line(line, sizeof line, stamp[0] ? stamp : "-", (int)getpid(), r) > 0)
        td_log_append(g_log_dir, TD_LOG_NAME, line, TD_LOG_CAP, real_close);
    errno = saved;
}

EXPORT void AirPlayReceiverSessionTearDown(void *session, void *request, int reason, unsigned char *out_done)
{
    td_teardown_fn next = (td_teardown_fn)sym(&p_teardown, "AirPlayReceiverSessionTearDown", 1);
    struct td_result r;
    if (!enabled()) {
        if (next != NULL)
            next(session, request, reason, out_done);
        return;
    }
    td_session_teardown(&g_t, &g_ops, next, session, request, reason, out_done, &r);
    log_teardown(&r);
}
