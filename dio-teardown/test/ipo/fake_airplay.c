/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Interposition test: fake libairplay, the last AirPlayReceiverSessionTearDown in the chain. */
#include <stddef.h>
void AirPlayReceiverSessionTearDown(void *session, void *request, int reason, unsigned char *out_done)
{
    (void)session; (void)reason;
    if (out_done)
        *out_done = request == NULL;   /* full teardown: done; single streams: not done */
}
