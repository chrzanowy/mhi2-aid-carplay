/* SPDX-License-Identifier: GPL-3.0-or-later */
/* pmcp-teardown core (see td_core.h). No interposition and no dlsym here: everything that touches the process goes
 * through the function pointers the caller passes. */
#include "td_core.h"

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <netinet/in.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <unistd.h>

#ifndef SHUT_RDWR
#define SHUT_RDWR 2
#endif

void td_init(struct td_table *t)
{
    int i;
    pthread_mutex_init(&t->mu, NULL);
    t->count = 0;
    t->dropped = 0;
    for (i = 0; i < TD_MAX; i++) {
        t->e[i].fd = -1;
        t->e[i].kind = TD_FREE;
        t->e[i].done = 0;
    }
}

int td_track(struct td_table *t, int fd, int kind)
{
    int i, slot = -1, rc = 0;
    if (fd < 0 || (kind != TD_LISTEN && kind != TD_CONN))
        return -1;
    pthread_mutex_lock(&t->mu);
    for (i = 0; i < TD_MAX; i++) {
        if (t->e[i].kind != TD_FREE && t->e[i].fd == fd) {
            slot = i;              /* stale entry with the same number: the new socket replaces it */
            break;
        }
        if (slot < 0 && t->e[i].kind == TD_FREE)
            slot = i;
    }
    if (slot < 0) {
        t->dropped++;
        rc = -1;
    } else {
        if (t->e[slot].kind == TD_FREE)
            t->count++;
        t->e[slot].fd = fd;
        t->e[slot].kind = (unsigned char)kind;
        t->e[slot].done = 0;
    }
    pthread_mutex_unlock(&t->mu);
    return rc;
}

int td_close(struct td_table *t, int fd, int (*close_fn)(int))
{
    int i;
    if (t->count != 0 && fd >= 0) {
        /* Removed under the lock before the real close: once close() has freed the number, no teardown can still
         * see it, so a socket that later gets the same number is never shut down by us. A teardown in progress
         * holds the lock, so this close waits for it and its shutdown() hits the still open socket. */
        pthread_mutex_lock(&t->mu);
        for (i = 0; i < TD_MAX; i++) {
            if (t->e[i].kind != TD_FREE && t->e[i].fd == fd) {
                t->e[i].kind = TD_FREE;
                t->e[i].fd = -1;
                t->e[i].done = 0;
                t->count--;
            }
        }
        pthread_mutex_unlock(&t->mu);
    }
    return close_fn(fd);
}

void td_shutdown_all(struct td_table *t, const struct td_ops *ops, struct td_result *r)
{
    struct td_result dummy;
    struct { struct sockaddr_storage ss; socklen_t len; } w[TD_MAX];
    int i, nw = 0;
    if (r == NULL) {
        memset(&dummy, 0, sizeof dummy);
        r = &dummy;
    }
    /* Under the lock only non-blocking calls: getsockname and shutdown. shutdown stays under the lock so that a
     * concurrent close() cannot free the number first (a socket that gets the number later is never shut down).
     * The loopback wake (connect, up to 200 ms per listener) runs after the lock is released, on the address read
     * here, never on the fd number. */
    pthread_mutex_lock(&t->mu);
    for (i = 0; i < TD_MAX; i++) {
        struct td_entry *e = &t->e[i];
        if (e->kind == TD_FREE)
            continue;
        if (e->done) {
            r->already++;
            continue;
        }
        if (e->kind == TD_LISTEN && ops->listener_addr != NULL && ops->wake_addr != NULL) {
            memset(&w[nw].ss, 0, sizeof w[nw].ss);
            w[nw].len = sizeof w[nw].ss;
            if (ops->listener_addr(e->fd, &w[nw].ss, &w[nw].len) == 0)
                nw++;
        }
        if (ops->shutdown_fn == NULL || ops->shutdown_fn(e->fd, SHUT_RDWR) != 0)
            r->errors++;
        if (e->kind == TD_LISTEN)
            r->listen_shut++;
        else
            r->conn_shut++;
        e->done = 1;
    }
    r->tracked = t->count;
    pthread_mutex_unlock(&t->mu);
    for (i = 0; i < nw; i++)
        if (ops->wake_addr(&w[i].ss, w[i].len) == 0)
            r->woken++;
}

/* A child of fork() has only the forking thread: a lock held by another thread at the fork would never be released,
 * and the parent's sockets are not the child's business. Fresh lock, empty table. */
void td_after_fork_child(struct td_table *t)
{
    int i;
    pthread_mutex_init(&t->mu, NULL);
    for (i = 0; i < TD_MAX; i++) {
        t->e[i].fd = -1;
        t->e[i].kind = TD_FREE;
        t->e[i].done = 0;
    }
    t->count = 0;
}

void td_session_teardown(struct td_table *t, const struct td_ops *ops, td_teardown_fn next, void *session,
                         void *request, int reason, unsigned char *out_done, struct td_result *r)
{
    struct td_result dummy;
    if (r == NULL)
        r = &dummy;
    memset(r, 0, sizeof *r);
    if (next == NULL) {
        r->next_missing = 1;
        r->tracked = t->count;
        return;
    }
    next(session, request, reason, out_done);
    /* The same rule core.so uses before it forgets its map-control session: the session is over when the caller
     * passed no outDone or libairplay set it. A teardown of single streams (outDone false) leaves the map alone. */
    r->final = (out_done == NULL || *out_done != 0);
    if (r->final)
        td_shutdown_all(t, ops, r);
    else
        r->tracked = t->count;
}

/* Connects to addr without blocking for more than wait_ms, then closes. 0 when the connect completed. */
static int td_poke(const struct td_sock *so, const struct sockaddr *addr, socklen_t len, int wait_ms)
{
    struct timeval tv;
    fd_set w;
    int s, fl, err = 0, rc = -1;
    socklen_t el = sizeof err;
    s = so->socket_fn(addr->sa_family, SOCK_STREAM, 0);
    if (s < 0)
        return -1;
    fl = fcntl(s, F_GETFL, 0);
    if (fl >= 0)
        fcntl(s, F_SETFL, fl | O_NONBLOCK);
    if (so->connect_fn(s, addr, len) == 0) {
        rc = 0;
    } else if (errno == EINPROGRESS && s < (int)FD_SETSIZE) {
        FD_ZERO(&w);
        FD_SET(s, &w);
        tv.tv_sec = wait_ms / 1000;
        tv.tv_usec = (wait_ms % 1000) * 1000;
        if (select(s + 1, NULL, &w, NULL, &tv) == 1 && so->getsockopt_fn(s, SOL_SOCKET, SO_ERROR, &err, &el) == 0
            && err == 0)
            rc = 0;
    }
    so->close_fn(s);
    return rc;
}

int td_listener_addr(const struct td_sock *so, int lfd, struct sockaddr_storage *ss, socklen_t *len)
{
    int saved = errno, rc = -1;
    if (so != NULL && so->getsockname_fn != NULL && ss != NULL && len != NULL) {
        memset(ss, 0, sizeof *ss);
        *len = sizeof *ss;
        if (so->getsockname_fn(lfd, (struct sockaddr *)ss, len) == 0
            && (ss->ss_family == AF_INET || ss->ss_family == AF_INET6))
            rc = 0;
    }
    errno = saved;
    return rc;
}

int td_wake_addr(const struct td_sock *so, const struct sockaddr_storage *in, socklen_t len, int wait_ms)
{
    struct sockaddr_storage ss;
    int saved = errno, rc = -1;
    (void)len;
    if (so == NULL || in == NULL || so->socket_fn == NULL || so->connect_fn == NULL || so->getsockopt_fn == NULL
        || so->close_fn == NULL)
        return -1;
    memcpy(&ss, in, sizeof ss);
    if (ss.ss_family == AF_INET) {
        struct sockaddr_in *a = (struct sockaddr_in *)&ss;
        if (a->sin_addr.s_addr == htonl(INADDR_ANY))
            a->sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        rc = td_poke(so, (struct sockaddr *)a, sizeof *a, wait_ms);
    } else if (ss.ss_family == AF_INET6) {
        struct sockaddr_in6 *a = (struct sockaddr_in6 *)&ss;
        static const unsigned char any[16];
        if (memcmp(a->sin6_addr.s6_addr, any, 16) != 0) {
            rc = td_poke(so, (struct sockaddr *)a, sizeof *a, wait_ms);
        } else {
            struct sockaddr_in v4;
            a->sin6_addr.s6_addr[15] = 1;                   /* ::1 */
            a->sin6_scope_id = 0;
            rc = td_poke(so, (struct sockaddr *)a, sizeof *a, wait_ms);
            if (rc != 0) {
                /* a dual-stack listener (IPV6_V6ONLY 0) also takes 127.0.0.1 */
                memset(&v4, 0, sizeof v4);
#if defined(__APPLE__) || defined(__QNXNTO__)
                v4.sin_len = sizeof v4;
#endif
                v4.sin_family = AF_INET;
                v4.sin_port = a->sin6_port;
                v4.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
                rc = td_poke(so, (struct sockaddr *)&v4, sizeof v4, wait_ms);
            }
        }
    }
    errno = saved;
    return rc;
}

int td_wake_listener(const struct td_sock *so, int lfd, int wait_ms)
{
    struct sockaddr_storage ss;
    socklen_t sl;
    if (td_listener_addr(so, lfd, &ss, &sl) != 0)
        return -1;
    return td_wake_addr(so, &ss, sl, wait_ms);
}

int td_is_core_path(const char *path)
{
    const char *b;
    if (path == NULL)
        return 0;
    b = strrchr(path, '/');
    b = b ? b + 1 : path;
    return strcmp(b, "core.so") == 0;
}

int td_format_line(char *buf, int size, const char *stamp, int pid, const struct td_result *r)
{
    const char *action;
    if (r->next_missing)
        action = "next-missing";
    else if (!r->final)
        action = "partial-skip";
    else if (r->listen_shut + r->conn_shut == 0)
        action = r->already ? "nothing-new" : "nothing-tracked";
    else
        action = "shutdown";
    return snprintf(buf, (size_t)size,
                    "%s pid=%d teardown action=%s n=%d listen=%d conn=%d woken=%d already=%d errors=%d tracked=%d\n",
                    stamp ? stamp : "-", pid, action, r->listen_shut + r->conn_shut, r->listen_shut, r->conn_shut,
                    r->woken, r->already, r->errors, r->tracked);
}

int td_log_append(const char *dir, const char *name, const char *line, long cap, int (*close_fn)(int))
{
    char path[256], old[260];
    struct stat st;
    int saved = errno, fd, rc = -1, n;
    size_t len;
    if (dir == NULL || name == NULL || line == NULL)
        goto out;
    if (stat(dir, &st) != 0 || !S_ISDIR(st.st_mode))
        goto out;
    n = snprintf(path, sizeof path, "%s/%s", dir, name);
    if (n <= 0 || n >= (int)sizeof path)
        goto out;
    snprintf(old, sizeof old, "%s.1", path);
    len = strlen(line);
    if (stat(path, &st) == 0 && (long)st.st_size + (long)len > cap)
        rename(path, old);
    fd = open(path, O_WRONLY | O_APPEND | O_CREAT, 0644);
    if (fd < 0)
        goto out;
    if (write(fd, line, len) == (ssize_t)len)
        rc = 0;
    close_fn(fd);
out:
    errno = saved;
    return rc;
}
