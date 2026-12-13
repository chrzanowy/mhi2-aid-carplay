/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Interposition test (Linux, LD_PRELOAD): the fake session shared by the fake core.so and the test program. */
#ifndef PMCP_IPO_H
#define PMCP_IPO_H
#include <pthread.h>
struct fake_session {
    pthread_mutex_t mu;
    int ref;
};
/* fake core.so: like core.so for stream 111, a listener on the any address of family, a detached thread that holds
 * a session reference (select 180 s -> accept -> close listener -> select 10 s + recv per frame). Returns the port. */
typedef int (*fake_setup_fn)(struct fake_session *s, int family);
typedef void (*teardown_fn)(void *session, void *request, int reason, unsigned char *out_done);
#endif
