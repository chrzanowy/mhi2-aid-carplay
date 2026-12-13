/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Interposition test: a fake core.so (built under exactly that name) that does what the real core.so does for the
 * AID map stream 111: listen, a detached reader thread holding a session reference, close on failure; and a
 * TearDown that calls the next definition (fake libairplay) and never touches the socket. */
#define _GNU_SOURCE 1
#include "ipo.h"
#include <dlfcn.h>
#include <errno.h>
#include <netinet/in.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <unistd.h>

struct ctx { int fd; struct fake_session *s; };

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

static void release(struct fake_session *s)
{
    pthread_mutex_lock(&s->mu);
    s->ref--;
    pthread_mutex_unlock(&s->mu);
}

static void *passive_listener_thread(void *arg)
{
    struct ctx *c = arg;
    char buf[128];
    int fd;
    if (wait_readable(c->fd, 180) <= 0 || (fd = accept(c->fd, NULL, NULL)) < 0) {
        close(c->fd);
        release(c->s);
        free(c);
        return NULL;
    }
    close(c->fd);
    for (;;)
        if (wait_readable(fd, 10) <= 0 || recv(fd, buf, sizeof buf, 0) <= 0)
            break;
    close(fd);
    release(c->s);
    free(c);
    return NULL;
}

int AirPlayReceiverSessionSetup(struct fake_session *s, int family)
{
    struct sockaddr_storage ss;
    socklen_t sl;
    int fd = socket(family, SOCK_STREAM, 0), zero = 0, port;
    pthread_t th;
    struct ctx *c;
    if (fd < 0)
        return -1;
    memset(&ss, 0, sizeof ss);
    if (family == AF_INET6) {
        struct sockaddr_in6 *a = (struct sockaddr_in6 *)&ss;
        setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &zero, sizeof zero);
        a->sin6_family = AF_INET6;
        a->sin6_addr = in6addr_any;
        sl = sizeof *a;
    } else {
        struct sockaddr_in *a = (struct sockaddr_in *)&ss;
        a->sin_family = AF_INET;
        sl = sizeof *a;
    }
    if (bind(fd, (struct sockaddr *)&ss, sl) != 0 || listen(fd, 1) != 0) {
        close(fd);
        return -1;
    }
    sl = sizeof ss;
    getsockname(fd, (struct sockaddr *)&ss, &sl);
    port = ntohs(family == AF_INET6 ? ((struct sockaddr_in6 *)&ss)->sin6_port : ((struct sockaddr_in *)&ss)->sin_port);
    c = calloc(1, sizeof *c);
    c->fd = fd;
    c->s = s;
    pthread_mutex_lock(&s->mu);
    s->ref++;
    pthread_mutex_unlock(&s->mu);
    pthread_create(&th, NULL, passive_listener_thread, c);
    pthread_detach(th);
    return port;
}

void AirPlayReceiverSessionTearDown(void *session, void *request, int reason, unsigned char *out_done)
{
    teardown_fn next = (teardown_fn)dlsym(RTLD_NEXT, "AirPlayReceiverSessionTearDown");
    if (next)
        next(session, request, reason, out_done);
}
