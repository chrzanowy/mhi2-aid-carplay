#!/usr/bin/env python3
"""Take every SD card path out of the MacsInSpace gal hook before it is built for pmcp. Host tool.

  python3 -I patch_no_sd.py SRC_DIR

The upstream hook reads its settings, writes its log and searches for helper binaries and libraries on the SD card
(/fs/sdb0, /fs/sda0) and in /tmp. Under pmcp the gal wrapper hands it one fixed settings file in /mnt/app/carplaymaps/aa
(GAL_HOOK_CONF), so nothing a card brings may change what runs inside gal or the programs it starts.
It also limits the hook log to GAL_HOOK_LOG_MAX_KB (default 128 KB, never unlimited); since A254-AA the gal wrapper puts
the log on /mnt/ota/pmcp/logs/aa (12 KB) and at the limit it moves to <log>.1 instead of being truncated. GAL_HOOK_NAV_LOG_MAX (1..200, default 6 as upstream) sets how many 0x8006/0x8007 navigation
messages of each kind are logged in hex; the gal wrapper raises it only for the one capture start (pmcp.sh aa-capture).
Each replacement must match exactly once; afterwards no "/fs/sd" may be left outside comments.
"""
import pathlib
import re
import sys

AA = "/mnt/app/carplaymaps/aa"
EDITS = {
    "src/gal_hook.c": [
        ('#define GAL_HOOK_LOG "/fs/sdb0/logs/gal_dualscreen.log"', '#define GAL_HOOK_LOG "/tmp/gal_dualscreen.log"'),
        ('candidates[1] = "/fs/sdb0/gal_dualscreen.conf";', 'candidates[1] = NULL;'),
        ('candidates[2] = "/fs/sda0/gal_dualscreen.conf";', 'candidates[2] = NULL;'),
        ('candidates[3] = "/eso/lib/gal_dualscreen/gal_dualscreen.conf";', 'candidates[3] = NULL;'),
        ('candidates[4] = "/tmp/gal_dualscreen.conf";', 'candidates[4] = NULL;'),
        # /ramdisk is 20 MB and the video ring takes 16 MB of it: the log limit is in KB (default 128 KB), never unlimited
        ('    const char *value = getenv("GAL_HOOK_LOG_MAX_MB");\n'
         '    unsigned long mb = value != NULL && *value != \'\\0\' ?\n'
         '        strtoul(value, NULL, 10) : GAL_HOOK_LOG_MAX_MB_DEFAULT;\n'
         '    if (mb == 0ul) return 0;\n'
         '    if (mb > 1024ul) mb = 1024ul;\n'
         '    return (off_t)(mb * 1024ul * 1024ul);',
         '    const char *value = getenv("GAL_HOOK_LOG_MAX_KB");\n'
         '    unsigned long kb = value != NULL && *value != \'\\0\' ? strtoul(value, NULL, 10) : 128ul;\n'
         '    if (kb == 0ul || kb > 1024ul) kb = 128ul;\n'
         '    return (off_t)(kb * 1024ul);'),
        # A254-AA: the hook log is on /mnt/ota now (the gal wrapper sets it, 12 KB): no write in GAL's threads, a
        # writer thread writes the RAM buffer once a second; at the limit the log moves to <log>.1 (2 files = 24 KB)
        (
         'static void hook_vlog(const char *level, const char *format, va_list arguments)\n'
         '{',
         '/* A254-AA: batched hook log. Records wait in g_lbuf (16 KB) and this thread writes them once a second in one go, so no\n'
         ' * GAL thread ever waits for the flash. At the limit (GAL_HOOK_LOG_MAX_KB) the log moves to <log>.1 and a new one starts.\n'
         ' * Lines that do not fit the buffer are counted and reported in the next batch; the last second before a crash is lost. */\n'
         '#define HOOK_LOG_BUF 16384u\n'
         'static char g_lbuf[HOOK_LOG_BUF];\n'
         'static size_t g_lbuf_n;\n'
         'static unsigned long g_lbuf_lost;\n'
         'static int g_lthread;                 /* 0 = not started, 1 = running, -1 = could not start (records dropped) */\n'
         '\n'
         'static void *hook_log_writer(void *arg)\n'
         '{\n'
         '    static char out[HOOK_LOG_BUF + 96u];\n'
         '    (void)arg;\n'
         '    for (;;) {\n'
         '        struct timespec pause = {1, 0};\n'
         '        size_t n, done = 0u;\n'
         '        unsigned long lost;\n'
         '        (void)nanosleep(&pause, NULL);\n'
         '        pthread_mutex_lock(&g_log_open_mutex);\n'
         '        n = g_lbuf_n;\n'
         '        memcpy(out, g_lbuf, n);\n'
         '        g_lbuf_n = 0u;\n'
         '        lost = g_lbuf_lost;\n'
         '        g_lbuf_lost = 0ul;\n'
         '        pthread_mutex_unlock(&g_log_open_mutex);\n'
         '        if (lost != 0ul) {\n'
         '            int k = snprintf(out + n, 96u, "gal_dualscreen level=WARN log buffer full: %lu records lost\\n", lost);\n'
         '            if (k > 0 && k < 96) n += (size_t)k;\n'
         '        }\n'
         '        if (n == 0u || g_log_fd < 0) continue;\n'
         '        {\n'
         '            struct stat st;\n'
         '            off_t max_bytes = hook_log_max_bytes();\n'
         '            if (max_bytes > 0 && fstat(g_log_fd, &st) == 0 && st.st_size + (off_t)n > max_bytes) {\n'
         '                const char *lp = getenv("GAL_HOOK_LOG");\n'
         '                char old_path[256];\n'
         "                if (lp != NULL && *lp == '/' && strlen(lp) < sizeof(old_path) - 2u) {\n"
         '                    int fd;\n'
         '                    snprintf(old_path, sizeof(old_path), "%s.1", lp);\n'
         '                    (void)rename(lp, old_path);\n'
         '                    fd = open(lp, O_WRONLY | O_CREAT | O_TRUNC | O_APPEND, 0666);\n'
         '                    if (fd >= 0) { (void)close(g_log_fd); g_log_fd = fd; }\n'
         '                } else {\n'
         '                    (void)ftruncate(g_log_fd, 0);\n'
         '                }\n'
         '            }\n'
         '        }\n'
         '        while (done < n) {\n'
         '            ssize_t w = write(g_log_fd, out + done, n - done);\n'
         '            if (w > 0) { done += (size_t)w; continue; }\n'
         '            if (w < 0 && errno == EINTR) continue;\n'
         '            break;\n'
         '        }\n'
         '    }\n'
         '    return NULL;\n'
         '}\n'
         '\n'
         'static void hook_vlog(const char *level, const char *format, va_list arguments)\n'
         '{'),
        (
         '        pthread_mutex_lock(&g_log_open_mutex);\n'
         '        {\n'
         '            struct stat st;\n'
         '            off_t max_bytes = hook_log_max_bytes();\n'
         '            if (max_bytes > 0 && fstat(g_log_fd, &st) == 0 &&\n'
         '                st.st_size + (off_t)length > max_bytes) {\n'
         '                /* Keep the active log bounded without relying on logrotate,\n'
         '                 * which is not available on the head unit. */\n'
         '                (void)ftruncate(g_log_fd, 0);\n'
         '            }\n'
         '        }\n'
         '        while (written < length) {\n'
         '            ssize_t w = write(g_log_fd, buffer + written, length - written);\n'
         '            if (w > 0) { written += (size_t)w; continue; }\n'
         '            if (w < 0 && errno == EINTR) continue;\n'
         '            break;\n'
         '        }\n'
         '        pthread_mutex_unlock(&g_log_open_mutex);',
         "        /* A254-AA: no file write in GAL's threads (the log is on /mnt/ota now): the record goes into a RAM\n"
         '         * buffer under the same mutex, whole or not at all, and hook_log_writer writes the buffer once a second. */\n'
         '        (void)written;\n'
         '        pthread_mutex_lock(&g_log_open_mutex);\n'
         '        if (g_lthread == 0) {\n'
         '            pthread_t th;\n'
         '            pthread_attr_t at;\n'
         '            pthread_attr_init(&at);\n'
         '            pthread_attr_setdetachstate(&at, PTHREAD_CREATE_DETACHED);\n'
         '            g_lthread = pthread_create(&th, &at, hook_log_writer, NULL) == 0 ? 1 : -1;\n'
         '            pthread_attr_destroy(&at);\n'
         '        }\n'
         '        if (g_lthread > 0 && g_lbuf_n + length <= sizeof(g_lbuf)) {\n'
         '            memcpy(g_lbuf + g_lbuf_n, buffer, length);\n'
         '            g_lbuf_n += length;\n'
         '        } else {\n'
         '            g_lbuf_lost++;\n'
         '        }\n'
         '        pthread_mutex_unlock(&g_log_open_mutex);'),
    ],
    "src/video_sink_hook.c": [
        # how many navigation messages of each kind are logged: GAL_HOOK_NAV_LOG_MAX (1..200), default 6 as upstream
        ('        static unsigned logged[2];\n'
         '        unsigned slot = g_channel_last_id[channel] == 0x8006u ? 0u : 1u;\n'
         '        if (logged[slot] < 6u) {',
         '        static unsigned logged[2], nav_max;\n'
         '        unsigned slot = g_channel_last_id[channel] == 0x8006u ? 0u : 1u;\n'
         '        if (nav_max == 0u) {\n'
         '            const char *v = getenv("GAL_HOOK_NAV_LOG_MAX");\n'
         '            unsigned long n = v != NULL && *v != \'\\0\' ? strtoul(v, NULL, 10) : 6ul;\n'
         '            nav_max = n >= 1ul && n <= 200ul ? (unsigned)n : 6u;\n'
         '        }\n'
         '        if (logged[slot] < nav_max) {'),
    ],
    "src/vc_player_mgr.c": [
        ('#define DMDT_FLUSH_PRELOAD   "LD_PRELOAD=/eso/lib/gal_dualscreen/libdmdt_flush.so:/mnt/app/eso/lib/gal_dualscreen/libdmdt_flush.so:'
         '/mnt/app/eso/lib/libdmdt_flush.so:/fs/sdb0/lib/libdmdt_flush.so:/fs/sda0/lib/libdmdt_flush.so"',
         '#define DMDT_FLUSH_PRELOAD   "LD_PRELOAD=%s/libdmdt_flush.so"' % AA),
        ('        "/fs/sdb0/stream-player",\n        "/fs/sda0/stream-player",\n        "./stream-player",\n'
         '        "/tmp/stream-player",\n', ''),
        ('setenv("LD_LIBRARY_PATH", "/proc/boot:/lib:/lib/dll:/usr/lib:/mnt/app/root/lib-target:/mnt/app/usr/lib:'
         '/mnt/app/armle/lib:/mnt/app/armle/lib/dll:/mnt/app/armle/usr/lib:/eso/lib:/mnt/app/eso/lib:/fs/sdb0/lib", 1);',
         'setenv("LD_LIBRARY_PATH", "/proc/boot:/lib:/lib/dll:/usr/lib:/mnt/app/root/lib-target:/mnt/app/usr/lib:'
         '/mnt/app/armle/lib:/mnt/app/armle/lib/dll:/mnt/app/armle/usr/lib:/eso/lib:/mnt/app/eso/lib", 1);'),
        ('(char *)"LD_LIBRARY_PATH=/proc/boot:/lib:/lib/dll:/usr/lib:/mnt/app/root/lib-target:/mnt/app/usr/lib:'
         '/mnt/app/armle/lib:/mnt/app/armle/lib/dll:/mnt/app/armle/usr/lib:/eso/lib:/mnt/app/eso/lib:/fs/sdb0/lib",',
         '(char *)"LD_LIBRARY_PATH=/proc/boot:/lib:/lib/dll:/usr/lib:/mnt/app/root/lib-target:/mnt/app/usr/lib:'
         '/mnt/app/armle/lib:/mnt/app/armle/lib/dll:/mnt/app/armle/usr/lib:/eso/lib:/mnt/app/eso/lib",'),
        ('(char *)"PATH=/proc/boot:/bin:/usr/bin:/usr/sbin:/sbin:/eso/bin:/mnt/app/eso/bin:/fs/sdb0/bin:/mnt/app/navigation",',
         '(char *)"PATH=/proc/boot:/bin:/usr/bin:/usr/sbin:/sbin:/eso/bin:/mnt/app/eso/bin:/mnt/app/navigation",'),
    ],
}


def strip_comments(text):
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def main():
    src = pathlib.Path(sys.argv[1])
    for rel, edits in EDITS.items():
        p = src / rel
        text = p.read_text()
        for old, new in edits:
            n = text.count(old)
            if n != 1:
                sys.exit("patch_no_sd: %s: expected 1 match, found %d: %r" % (rel, n, old[:70]))
            text = text.replace(old, new)
        p.write_text(text)
    left = []
    for p in sorted(src.rglob("*.[ch]")):
        code = strip_comments(p.read_text())
        for word in ("/fs/sd", "gal_dualscreen.conf\""):
            if word in code:
                left.append("%s: %s" % (p.relative_to(src), word))
    if left:
        sys.exit("patch_no_sd: still in the code: " + ", ".join(left))
    print("patch_no_sd: OK")


if __name__ == "__main__":
    main()
