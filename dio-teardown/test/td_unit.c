/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Host unit tests for td_core.c (macOS and Linux): real loopback TCP sockets and threads that behave like core.so's
 * passive_listener_thread (select with a long timeout, then recv; on failure close the fd and drop the session
 * reference). The teardown runs with the real shutdown() and the real loopback fallback for listeners.
 * Prints one "ok"/"FAILED" line per check and "UNIT TESTS: N ok, M failed". */
#include "td_core.h"

#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

static int n_ok, n_fail;
static struct td_table T;

#define CHECK(cond, ...) do { if (cond) { n_ok++; printf("ok      "); } else { n_fail++; printf("FAILED  "); } \
    printf(__VA_ARGS__); printf("\n"); fflush(stdout); } while (0)

static long now_ms(void)
{
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return tv.tv_sec * 1000L + tv.tv_usec / 1000;
}

static int real_close(int fd) { return close(fd); }

static int shut_calls;
static int counting_shutdown(int fd, int how) { shut_calls++; return shutdown(fd, how); }

static int sock_connect(int fd, const struct sockaddr *a, socklen_t l) { return connect(fd, a, l); }
static int sock_getsockname(int fd, struct sockaddr *a, socklen_t *l) { return getsockname(fd, a, l); }
static int sock_getsockopt(int fd, int lv, int n, void *v, socklen_t *l) { return getsockopt(fd, lv, n, v, l); }
static const struct td_sock SOCK = { socket, sock_connect, sock_getsockname, sock_getsockopt, real_close };
static int laddr(int lfd, struct sockaddr_storage *ss, socklen_t *l) { return td_listener_addr(&SOCK, lfd, ss, l); }
static int waddr(const struct sockaddr_storage *ss, socklen_t l) { return td_wake_addr(&SOCK, ss, l, 200); }
static volatile int slow_wake_started;
static int slow_waddr(const struct sockaddr_storage *ss, socklen_t l) { slow_wake_started = 1; usleep(600000); return waddr(ss, l); }

static const struct td_ops OPS = { counting_shutdown, laddr, waddr };
static const struct td_ops OPS_NOWAKE = { counting_shutdown, NULL, NULL };
static const struct td_ops OPS_SLOW = { counting_shutdown, laddr, slow_waddr };

/* ---- fake "core" session and reader thread ---- */
struct session { volatile int ref; pthread_mutex_t mu; };
static void sess_release(struct session *s) { pthread_mutex_lock(&s->mu); s->ref--; pthread_mutex_unlock(&s->mu); }
static int sess_ref(struct session *s) { int r; pthread_mutex_lock(&s->mu); r = s->ref; pthread_mutex_unlock(&s->mu); return r; }

struct reader {
    struct session *s;
    int fd;                 /* listen fd (listener mode) or connected fd */
    int listener;           /* 1: wait for accept first, as core.so does for stream 111 */
    volatile int recv_rc;   /* last recv result */
    volatile long end_ms;
    volatile int accepted;  /* listener mode: accept succeeded */
};

static int wait_readable(int fd, int seconds)
{
    fd_set r;
    struct timeval tv;
    int rc;
    do {
        FD_ZERO(&r);
        FD_SET(fd, &r);
        tv.tv_sec = seconds;
        tv.tv_usec = 0;
        rc = select(fd + 1, &r, NULL, NULL, &tv);
    } while (rc < 0 && errno == EINTR);
    return rc;
}

static void *reader_thread(void *arg)
{
    struct reader *r = arg;
    char buf[128];
    int fd = r->fd;
    if (r->listener) {
        if (wait_readable(fd, 180) <= 0)
            goto done_listen;
        int c = accept(fd, NULL, NULL);
        if (c < 0)
            goto done_listen;
        r->accepted = 1;
        td_track(&T, c, TD_CONN);
        td_close(&T, fd, real_close);
        fd = c;
    }
    for (;;) {
        if (wait_readable(fd, 10) <= 0) {
            r->recv_rc = -2;
            break;
        }
        r->recv_rc = (int)recv(fd, buf, sizeof buf, 0);
        if (r->recv_rc <= 0)
            break;
    }
    td_close(&T, fd, real_close);
    r->end_ms = now_ms();
    sess_release(r->s);
    return NULL;
done_listen:
    td_close(&T, fd, real_close);
    r->end_ms = now_ms();
    sess_release(r->s);
    return NULL;
}

static int make_listener(int family, int *port)
{
    int fd = socket(family, SOCK_STREAM, 0), one = 1;
    struct sockaddr_storage ss;
    socklen_t sl;
    if (fd < 0)
        return -1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    memset(&ss, 0, sizeof ss);
    if (family == AF_INET6) {
        struct sockaddr_in6 *a = (struct sockaddr_in6 *)&ss;
        int zero = 0;
        setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &zero, sizeof zero);
        a->sin6_family = AF_INET6;
        a->sin6_addr = in6addr_any;
        sl = sizeof *a;
    } else {
        struct sockaddr_in *a = (struct sockaddr_in *)&ss;
        a->sin_family = AF_INET;
        a->sin_addr.s_addr = htonl(INADDR_ANY);
        sl = sizeof *a;
    }
    if (bind(fd, (struct sockaddr *)&ss, sl) != 0 || listen(fd, 1) != 0) {
        close(fd);
        return -1;
    }
    sl = sizeof ss;
    getsockname(fd, (struct sockaddr *)&ss, &sl);
    *port = ntohs(family == AF_INET6 ? ((struct sockaddr_in6 *)&ss)->sin6_port : ((struct sockaddr_in *)&ss)->sin_port);
    return fd;
}

static int connect_v4(int port)
{
    struct sockaddr_in a;
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    memset(&a, 0, sizeof a);
    a.sin_family = AF_INET;
    a.sin_port = htons((unsigned short)port);
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (connect(fd, (struct sockaddr *)&a, sizeof a) != 0) {
        close(fd);
        return -1;
    }
    return fd;
}

static int wait_ref0(struct session *s, long limit_ms)
{
    long t0 = now_ms();
    while (sess_ref(s) != 0 && now_ms() - t0 < limit_ms)
        usleep(2000);
    return sess_ref(s) == 0;
}

/* fake next teardown (libairplay through core.so) */
static int next_calls;
static void *next_session;
static void fake_next(void *session, void *request, int reason, unsigned char *out_done)
{
    (void)reason;
    next_calls++;
    next_session = session;
    if (out_done)
        *out_done = request == NULL;      /* full teardown: done; teardown of single streams: not done */
}

/* a. teardown while the reader waits in select(10 s) + recv on a connected TCP socket */
static void test_a(void)
{
    struct session s = { 1, PTHREAD_MUTEX_INITIALIZER };
    struct reader r;
    pthread_t th;
    int port, lfd = make_listener(AF_INET, &port), cli, srv;
    unsigned char done = 0;
    struct td_result res;
    long t0;
    cli = connect_v4(port);
    srv = accept(lfd, NULL, NULL);
    close(lfd);
    td_init(&T);
    td_track(&T, srv, TD_CONN);
    memset(&r, 0, sizeof r);
    r.s = &s; r.fd = srv;
    pthread_create(&th, NULL, reader_thread, &r);
    usleep(100000);
    shut_calls = 0;
    t0 = now_ms();
    td_session_teardown(&T, &OPS, fake_next, &s, NULL, 0, &done, &res);
    int ok0 = wait_ref0(&s, 2000);
    long dt = r.end_ms - t0;
    pthread_join(th, NULL);
    CHECK(res.final == 1 && res.conn_shut == 1 && shut_calls == 1, "a: final teardown shut the connected socket (n=%d)",
          res.conn_shut);
    CHECK(ok0 && r.recv_rc <= 0 && dt < 200, "a: recv returned %d after %ld ms (<200), session ref %d",
          r.recv_rc, dt, sess_ref(&s));
    CHECK(T.count == 0, "a: the reader's close removed the fd from the table");
    close(cli);
}

/* b. teardown before accept: the reader waits in select(180 s) on the listening socket */
static void test_b(int family, const struct td_ops *ops, const char *name, int must)
{
    struct session s = { 1, PTHREAD_MUTEX_INITIALIZER };
    struct reader r;
    pthread_t th;
    int port, lfd = make_listener(family, &port);
    unsigned char done = 0;
    struct td_result res;
    long t0;
    if (lfd < 0) {
        printf("skip    b %s: no listener for this family on this host\n", name);
        return;
    }
    td_init(&T);
    td_track(&T, lfd, TD_LISTEN);
    memset(&r, 0, sizeof r);
    r.s = &s; r.fd = lfd; r.listener = 1;
    pthread_create(&th, NULL, reader_thread, &r);
    usleep(100000);
    t0 = now_ms();
    td_session_teardown(&T, ops, fake_next, &s, NULL, 0, &done, &res);
    int ok0 = wait_ref0(&s, 1500);
    if (must) {
        CHECK(ok0 && r.end_ms - t0 < 1000, "b %s: listener thread ended %ld ms after teardown (%s; woken=%d)", name,
              ok0 ? r.end_ms - t0 : -1L, r.accepted ? "accepted the loopback poke, read EOF" : "select/accept failed",
              res.woken);
    } else {
        printf("info    b %s: shutdown() alone %s the listener on this host (%ld ms)\n", name,
               ok0 ? "woke" : "did NOT wake", ok0 ? r.end_ms - t0 : -1L);
    }
    if (!ok0) {
        /* free the thread: connect so that it accepts, then let it read EOF */
        int c = connect_v4(port);
        if (c >= 0)
            close(c);
        wait_ref0(&s, 3000);
        if (sess_ref(&s) != 0) {
            printf("info    b %s: thread still blocked, detaching it\n", name);
            pthread_detach(th);
            return;
        }
    }
    pthread_join(th, NULL);
}

/* c. core closed its fd before the teardown and an unrelated socket got the same number */
static void test_c(void)
{
    int port, lfd = make_listener(AF_INET, &port), sv[2], reused, ok;
    unsigned char done = 0;
    char b = 'x', got = 0;
    struct td_result res;
    td_init(&T);
    td_track(&T, lfd, TD_LISTEN);
    td_close(&T, lfd, real_close);
    socketpair(AF_UNIX, SOCK_STREAM, 0, sv);
    reused = sv[0] == lfd ? sv[0] : sv[1] == lfd ? sv[1] : -1;
    shut_calls = 0;
    td_session_teardown(&T, &OPS, fake_next, (void *)1, NULL, 0, &done, &res);
    ok = write(sv[0], &b, 1) == 1 && read(sv[1], &got, 1) == 1 && got == 'x'
         && write(sv[1], &b, 1) == 1 && read(sv[0], &got, 1) == 1;
    CHECK(reused >= 0, "c: the closed number %d was reused by the unrelated socket", lfd);
    CHECK(shut_calls == 0 && res.listen_shut + res.conn_shut == 0 && ok,
          "c: teardown did not touch the reused fd (shutdown calls %d, socket still works %d)", shut_calls, ok);
    close(sv[0]);
    close(sv[1]);
}

/* d. caller recognition: only an object named core.so counts (the interposition test checks the real path) */
static void test_d(void)
{
    CHECK(td_is_core_path("/mnt/app/carplaymaps/core.so") && td_is_core_path("core.so")
          && td_is_core_path("./core.so"), "d: core.so recognised by basename");
    CHECK(!td_is_core_path("/mnt/app/carplaymaps/libcardshim.so") && !td_is_core_path("/x/libcore.so")
          && !td_is_core_path("/x/core.so.1") && !td_is_core_path("/x/core.so/") && !td_is_core_path(NULL)
          && !td_is_core_path(""), "d: other objects are not core.so");
}

/* e. double teardown, NULL session, partial teardown */
static void test_e(void)
{
    int sv[2];
    unsigned char done = 0;
    struct td_result r1, r2, r3, rp;
    socketpair(AF_UNIX, SOCK_STREAM, 0, sv);
    td_init(&T);
    td_track(&T, sv[0], TD_CONN);
    shut_calls = 0; next_calls = 0;
    done = 1;
    td_session_teardown(&T, &OPS, fake_next, (void *)1, (void *)1, 0, &done, &rp);   /* single streams */
    CHECK(rp.final == 0 && shut_calls == 0 && next_calls == 1 && T.count == 1,
          "e: partial teardown (outDone false) calls next and leaves the sockets alone");
    td_session_teardown(&T, &OPS, fake_next, (void *)1, NULL, 0, &done, &r1);
    td_session_teardown(&T, &OPS, fake_next, (void *)1, NULL, 0, &done, &r2);
    CHECK(r1.conn_shut == 1 && r2.conn_shut == 0 && r2.already == 1 && shut_calls == 1 && next_calls == 3,
          "e: second teardown shuts nothing again (already=%d, shutdown calls %d)", r2.already, shut_calls);
    next_session = (void *)7;
    td_session_teardown(&T, &OPS, fake_next, NULL, NULL, 0, NULL, &r3);
    CHECK(next_session == NULL && r3.final == 1 && r3.listen_shut + r3.conn_shut == 0 && shut_calls == 1,
          "e: NULL session and NULL outDone: passed on, no new shutdown");
    td_session_teardown(&T, &OPS, fake_next, (void *)1, NULL, 0, &done, NULL);
    CHECK(shut_calls == 1, "e: NULL result pointer accepted");
    td_close(&T, sv[0], real_close);
    close(sv[1]);
    CHECK(T.count == 0, "e: close after teardown removes the done entry");
}

/* f. next teardown symbol missing */
static void test_f(void)
{
    int sv[2];
    unsigned char done = 1;
    struct td_result r;
    char line[256];
    socketpair(AF_UNIX, SOCK_STREAM, 0, sv);
    td_init(&T);
    td_track(&T, sv[0], TD_CONN);
    shut_calls = 0;
    td_session_teardown(&T, &OPS, NULL, (void *)1, NULL, 0, &done, &r);
    td_format_line(line, sizeof line, "-", 1, &r);
    CHECK(r.next_missing == 1 && shut_calls == 0 && strstr(line, "action=next-missing") != NULL,
          "f: no next teardown: nothing done, logged as next-missing");
    td_close(&T, sv[0], real_close);
    close(sv[1]);
}

/* misc: full table, stale entry replaced, empty-table close fast path */
static void test_table(void)
{
    int i, rc = 0;
    td_init(&T);
    for (i = 0; i < TD_MAX; i++)
        rc |= td_track(&T, 1000 + i, TD_CONN);
    CHECK(rc == 0 && td_track(&T, 2000, TD_CONN) == -1 && T.dropped == 1, "table: full table drops and counts");
    CHECK(td_track(&T, 1000, TD_LISTEN) == 0 && T.count == TD_MAX, "table: same fd number replaces the stale entry");
    td_init(&T);
    CHECK(td_close(&T, -1, real_close) == -1 && T.count == 0, "table: close on an empty table goes straight through");
}

static long fsize(const char *p)
{
    struct stat st;
    return stat(p, &st) == 0 ? (long)st.st_size : -1;
}

/* h. log: 16 KB cap with one .1 copy, nothing when the directory is missing */
static void test_h(const char *dir)
{
    char path[512], old[512], line[256], missing[512];
    struct td_result r;
    int i, rc = 0;
    long total = 0;
    snprintf(path, sizeof path, "%s/dio-teardown.log", dir);
    snprintf(old, sizeof old, "%s/dio-teardown.log.1", dir);
    unlink(path);
    unlink(old);
    memset(&r, 0, sizeof r);
    r.final = 1; r.conn_shut = 1; r.tracked = 1;
    td_format_line(line, sizeof line, "2026-12-13 12:00:00.000", 1234, &r);
    CHECK(strcmp(line, "2026-12-13 12:00:00.000 pid=1234 teardown action=shutdown n=1 listen=0 conn=1 woken=0 "
                 "already=0 errors=0 tracked=1\n") == 0, "h: log line format");
    errno = 4242;
    for (i = 0; i < 400 && rc == 0; i++) {
        rc = td_log_append(dir, "dio-teardown.log", line, TD_LOG_CAP, real_close);
        total += (long)strlen(line);
    }
    CHECK(rc == 0 && errno == 4242, "h: %d lines written, errno untouched", i);
    CHECK(fsize(old) > 0 && fsize(old) <= TD_LOG_CAP && fsize(path) > 0 && fsize(path) <= TD_LOG_CAP
          && fsize(old) + fsize(path) <= total, "h: rotated: log %ld bytes, .1 %ld bytes (cap %d)", fsize(path),
          fsize(old), TD_LOG_CAP);
    snprintf(missing, sizeof missing, "%s/absent", dir);
    CHECK(td_log_append(missing, "dio-teardown.log", line, TD_LOG_CAP, real_close) == -1 && fsize(missing) == -1,
          "h: no log and no directory created when the directory is absent");
    CHECK(td_log_append(path, "x.log", line, TD_LOG_CAP, real_close) == -1, "h: a regular file is not a log directory");
}

/* k. close() in another thread while a teardown wakes a listener (slow wake of 600 ms) does not wait for the wake */
struct closer { int fd; volatile long ms; };
static void *closer_thread(void *arg)
{
    struct closer *c = arg;
    long t0;
    while (!slow_wake_started)
        usleep(1000);
    t0 = now_ms();
    td_close(&T, c->fd, real_close);
    c->ms = now_ms() - t0;
    return NULL;
}

static void test_k(void)
{
    int port, lfd = make_listener(AF_INET, &port), sv[2];
    unsigned char done = 0;
    struct td_result res;
    struct closer c;
    pthread_t th;
    long t0, dt;
    td_init(&T);
    socketpair(AF_UNIX, SOCK_STREAM, 0, sv);
    td_track(&T, lfd, TD_LISTEN);
    td_track(&T, sv[0], TD_CONN);
    slow_wake_started = 0;
    c.fd = sv[1]; c.ms = -1;           /* an unrelated close while the table is in use: takes the lock */
    pthread_create(&th, NULL, closer_thread, &c);
    t0 = now_ms();
    td_session_teardown(&T, &OPS_SLOW, fake_next, (void *)1, NULL, 0, &done, &res);
    dt = now_ms() - t0;
    pthread_join(th, NULL);
    CHECK(dt >= 550 && c.ms >= 0 && c.ms < 100, "k: close() during a %ld ms listener wake took %ld ms (<100)", dt, c.ms);
    CHECK(res.listen_shut == 1 && res.conn_shut == 1, "k: the teardown still shut both sockets");
    td_close(&T, lfd, real_close);
    td_close(&T, sv[0], real_close);
}

/* l. fork child: a lock held at the fork (by a thread the child does not have) is replaced, the table is empty */
static void test_l(void)
{
    int sv[2];
    td_init(&T);
    socketpair(AF_UNIX, SOCK_STREAM, 0, sv);
    td_track(&T, sv[0], TD_CONN);
    pthread_mutex_lock(&T.mu);
    td_after_fork_child(&T);
    CHECK(pthread_mutex_trylock(&T.mu) == 0 && T.count == 0, "l: after fork the child has a free lock and an empty table");
    pthread_mutex_unlock(&T.mu);
    close(sv[0]);
    close(sv[1]);
}

int main(int argc, char **argv)
{
    const char *dir = argc > 1 ? argv[1] : ".";
    mkdir(dir, 0755);
    test_a();
    test_b(AF_INET, &OPS_NOWAKE, "v4 shutdown only", 0);
    test_b(AF_INET6, &OPS_NOWAKE, "v6 shutdown only", 0);
    test_b(AF_INET, &OPS, "v4 with loopback fallback", 1);
    test_b(AF_INET6, &OPS, "v6-any (like core.so) with loopback fallback", 1);
    test_c();
    test_d();
    test_e();
    test_f();
    test_k();
    test_l();
    test_table();
    test_h(dir);
    printf("UNIT TESTS: %d ok, %d failed\n", n_ok, n_fail);
    return n_fail != 0;
}
