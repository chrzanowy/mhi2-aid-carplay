/* SPDX-License-Identifier: GPL-3.0-or-later */
/* pmcp-teardown core: the fd table and the teardown action, without any interposition, so that the host tests can
 * drive it with injected function pointers. The thin layer that interposes listen/accept/close and
 * AirPlayReceiverSessionTearDown inside the factory dio_manager is pmcp_teardown.c.
 *
 * Why: core.so (closed, upstream) starts a detached reader thread for the AID map stream (type 111) that holds a
 * reference on the AirPlay session while it waits in select() (180 s before accept, 10 s per frame wait after it).
 * After the cable is unplugged no FIN/RST arrives, so the session is not finalized in time and the factory
 * SmartPhoneIntegrator kills dio_manager after its 3 s stop timeout. On a final session teardown this module calls
 * shutdown(fd, SHUT_RDWR) (never close) on every socket core.so created with listen/accept, which wakes the reader;
 * the reader then closes its fd and drops the session reference by itself. Idea: luka-dev/mib2q-carplay-rgi 04148b8.
 */
#ifndef PMCP_TD_CORE_H
#define PMCP_TD_CORE_H

#include <pthread.h>
#include <sys/socket.h>

#define TD_MAX 16            /* core.so has one 111 listener or connection per session; 16 leaves room for leaks */
#define TD_LOG_CAP 16384     /* dio-teardown.log is moved to dio-teardown.log.1 before it would grow past this */

enum td_kind { TD_FREE = 0, TD_LISTEN = 1, TD_CONN = 2 };

struct td_entry {
    int fd;
    unsigned char kind;      /* enum td_kind */
    unsigned char done;      /* 1: already shut down by a teardown, kept until the owner closes it */
};

struct td_table {
    pthread_mutex_t mu;
    volatile int count;      /* entries in use; written under mu, read without it on the close() fast path */
    unsigned dropped;        /* track requests lost because the table was full */
    struct td_entry e[TD_MAX];
};

/* The functions the teardown needs; the interposition layer passes the real ones, the tests pass fakes. */
struct td_ops {
    int (*shutdown_fn)(int fd, int how);
    /* Optional pair (either NULL: no wake): wake a listener whose select() did not return after shutdown() (the QNX
     * io-pkt behaviour on a shut down listening socket is unverified). listener_addr (getsockname, fast) runs under
     * the table lock before the shutdown; wake_addr (a loopback connect of up to 200 ms, then close) runs after the
     * lock is released, on the recorded address only, so close() in other threads never waits for it. */
    int (*listener_addr)(int listen_fd, struct sockaddr_storage *ss, socklen_t *len);
    int (*wake_addr)(const struct sockaddr_storage *ss, socklen_t len);
};

struct td_result {
    int final;               /* 1: the teardown ended the session (outDone NULL or *outDone != 0) */
    int next_missing;        /* 1: no next AirPlayReceiverSessionTearDown, nothing was done */
    int listen_shut;         /* listening sockets shut down */
    int conn_shut;           /* connected sockets shut down */
    int woken;               /* listeners for which wake_listener() reported a connection */
    int already;             /* entries skipped because an earlier teardown handled them */
    int errors;              /* shutdown() calls that failed (the entry is marked done anyway) */
    int tracked;             /* entries in the table after the teardown */
};

/* Socket functions for td_wake_listener (libsocket on QNX, so the preload looks them up with dlsym). */
struct td_sock {
    int (*socket_fn)(int domain, int type, int protocol);
    int (*connect_fn)(int fd, const struct sockaddr *addr, socklen_t len);
    int (*getsockname_fn)(int fd, struct sockaddr *addr, socklen_t *len);
    int (*getsockopt_fn)(int fd, int level, int name, void *val, socklen_t *len);
    int (*close_fn)(int fd);
};

typedef void (*td_teardown_fn)(void *session, void *request, int reason, unsigned char *out_done);

void td_init(struct td_table *t);
/* Records fd (kind TD_LISTEN or TD_CONN). A stale entry with the same number (closed behind our back) is replaced.
 * Returns 0, or -1 when the table is full (counted in dropped). */
int td_track(struct td_table *t, int fd, int kind);
/* close() for every caller: removes fd from the table under the lock, then calls close_fn. With an empty table no
 * lock is taken. */
int td_close(struct td_table *t, int fd, int (*close_fn)(int));
/* Shuts down every entry not yet done and marks it done. Idempotent. Fills r (may be NULL). */
void td_shutdown_all(struct td_table *t, const struct td_ops *ops, struct td_result *r);
/* The interposed AirPlayReceiverSessionTearDown: calls next (core.so's, which calls libairplay's), then, if the
 * teardown was final, td_shutdown_all. next NULL: nothing happens, r->next_missing = 1. */
void td_session_teardown(struct td_table *t, const struct td_ops *ops, td_teardown_fn next, void *session,
                         void *request, int reason, unsigned char *out_done, struct td_result *r);
/* Fallback for a listener that shutdown() did not wake (unverified on QNX io-pkt): connects to the listener's own
 * port on loopback (unspecified address: 127.0.0.1, or ::1 then 127.0.0.1 for IPv6), waits at most wait_ms for the
 * connect and closes. If the listener is still alive, core.so accepts, reads end of file, closes and drops the
 * session; if shutdown() already killed it, the connect is refused. 0 when a connect completed. */
int td_listener_addr(const struct td_sock *so, int listen_fd, struct sockaddr_storage *ss, socklen_t *len);
int td_wake_addr(const struct td_sock *so, const struct sockaddr_storage *ss, socklen_t len, int wait_ms);
int td_wake_listener(const struct td_sock *so, int listen_fd, int wait_ms);
void td_after_fork_child(struct td_table *t);
/* 1 when path names core.so (basename exactly "core.so"). */
int td_is_core_path(const char *path);
/* Formats one log line for a teardown (no trailing newline is needed by the caller: it is included). */
int td_format_line(char *buf, int size, const char *stamp, int pid, const struct td_result *r);
/* Best effort append of line to dir/name; nothing when dir is NULL or not a directory. Before writing, a file that
 * would grow past cap is moved to name.1 (one copy). close_fn is the real close (never the interposed one).
 * Returns 0 when written, -1 otherwise; never touches errno for the caller (saved and restored). */
int td_log_append(const char *dir, const char *name, const char *line, long cap, int (*close_fn)(int));

#endif
