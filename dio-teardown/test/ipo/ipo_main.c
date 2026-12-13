/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Interposition test program (Linux). Run with LD_PRELOAD=pmcp-teardown.so:core.so (fake core) or with
 * LD_PRELOAD=pmcp-teardown.so only (mode nonext). Modes: connected, listen, off, nonext.
 * Prints one "ok"/"FAILED" line per check; exit status = number of failed checks. */
#define _GNU_SOURCE 1
#include "ipo.h"
#include <arpa/inet.h>
#include <dlfcn.h>
#include <netinet/in.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

static int fails;
#define CHECK(cond, ...) do { int c_ = (cond); printf(c_ ? "ok      " : "FAILED  "); printf(__VA_ARGS__); \
    printf("\n"); fflush(stdout); fails += !c_; } while (0)

static struct fake_session S = { PTHREAD_MUTEX_INITIALIZER, 0 };

static int ref(void) { int r; pthread_mutex_lock(&S.mu); r = S.ref; pthread_mutex_unlock(&S.mu); return r; }
static long now_ms(void) { struct timeval tv; gettimeofday(&tv, NULL); return tv.tv_sec * 1000L + tv.tv_usec / 1000; }
static long wait_ref0(long limit)
{
    long t0 = now_ms();
    while (ref() != 0 && now_ms() - t0 < limit)
        usleep(2000);
    return ref() == 0 ? now_ms() - t0 : -1;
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

/* the test program's own listen/accept (not core.so): must not be tracked */
static int own_pair(int *cli, int *srv)
{
    struct sockaddr_in a;
    socklen_t sl = sizeof a;
    int l = socket(AF_INET, SOCK_STREAM, 0);
    memset(&a, 0, sizeof a);
    a.sin_family = AF_INET;
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(l, (struct sockaddr *)&a, sizeof a) != 0 || listen(l, 1) != 0)
        return -1;
    getsockname(l, (struct sockaddr *)&a, &sl);
    *cli = connect_v4(ntohs(a.sin_port));
    *srv = accept(l, NULL, NULL);
    return l;
}

static int pair_works(int a, int b)
{
    char x = 'q', y = 0;
    return send(a, &x, 1, 0) == 1 && recv(b, &y, 1, 0) == 1 && y == 'q' && send(b, &x, 1, 0) == 1
           && recv(a, &y, 1, 0) == 1;
}

int main(int argc, char **argv)
{
    const char *mode = argc > 1 ? argv[1] : "connected";
    teardown_fn td = (teardown_fn)dlsym(RTLD_DEFAULT, "AirPlayReceiverSessionTearDown");
    fake_setup_fn setup = (fake_setup_fn)dlsym(RTLD_DEFAULT, "AirPlayReceiverSessionSetup");
    unsigned char done = 0;
    int port, cli = -1, ocli = -1, osrv = -1, ol;
    long dt;
    Dl_info info;

    CHECK(td != NULL && dladdr((void *)td, &info) && strstr(info.dli_fname, "pmcp-teardown.so") != NULL,
          "%s: AirPlayReceiverSessionTearDown resolves to the preload (%s)", mode, td ? info.dli_fname : "none");
    if (strcmp(mode, "nonext") == 0) {
        CHECK(setup == NULL, "nonext: no core.so loaded");
        td(NULL, NULL, 0, NULL);
        td(&S, NULL, 0, &done);
        CHECK(1, "nonext: teardown without a next definition returned, no crash");
        return fails;
    }
    CHECK(setup != NULL && dladdr((void *)setup, &info) && strstr(info.dli_fname, "core.so") != NULL,
          "%s: AirPlayReceiverSessionSetup comes from core.so, the preload does not define it", mode);
    port = setup(&S, AF_INET6);            /* core.so listens on in6addr_any */
    CHECK(port > 0 && ref() == 1, "%s: fake core listener on port %d, session ref 1", mode, port);
    ol = own_pair(&ocli, &osrv);
    if (strcmp(mode, "listen") != 0) {
        cli = connect_v4(port);            /* dual-stack listener */
        CHECK(cli >= 0, "%s: client connected to the core listener", mode);
    }
    usleep(150000);
    td(&S, (void *)1, 0, &done);          /* single streams: not final */
    usleep(300000);
    CHECK(ref() == 1, "%s: partial teardown left the reader alone (ref %d)", mode, ref());
    td(&S, NULL, 0, &done);
    if (strcmp(mode, "off") == 0) {
        usleep(500000);
        CHECK(ref() == 1, "off: off switch: reader still blocked 500 ms after a final teardown (pass-through)");
        close(cli);
        dt = wait_ref0(2000);
        CHECK(dt >= 0, "off: reader ended after the client closed");
    } else if (strcmp(mode, "listen") == 0) {
        dt = wait_ref0(1500);
        CHECK(dt >= 0 && dt < 1000, "listen: listener thread ended %ld ms after the final teardown (<1000)", dt);
    } else {
        dt = wait_ref0(1000);
        CHECK(dt >= 0 && dt < 200, "connected: reader woke and dropped the session %ld ms after teardown (<200)", dt);
        td(&S, NULL, 0, &done);
        td(NULL, NULL, 0, NULL);
        CHECK(ref() == 0, "connected: double teardown and NULL session: no crash");
        close(cli);
    }
    CHECK(pair_works(ocli, osrv), "%s: the program's own listen/accept sockets were not touched", mode);
    close(ocli);
    close(osrv);
    close(ol);
    return fails;
}
