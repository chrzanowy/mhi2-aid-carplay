#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Linux part of the host tests (run by run_tests.sh inside a container with gcc, network off): the unit tests and
# the LD_PRELOAD interposition test with a fake core.so and a fake libairplay. Usage: linux_tests.sh SRC TEST OUT
set -u
SRC=$1; T=$2; B=$3
mkdir -p "$B/logs" "$B/ipo"
CC=${CC:-gcc}
CF="-std=gnu99 -O2 -Wall -Wextra -Werror -pthread"
fail=0
ok() { echo "ok      $*"; }
bad() { echo "FAILED  $*"; fail=$((fail + 1)); }

$CC $CF -I"$SRC" "$SRC/td_core.c" "$T/td_unit.c" -o "$B/td_unit" || { echo "FAILED build td_unit"; exit 1; }
"$B/td_unit" "$B/logs" || fail=$((fail + 1))

I="$B/ipo"
$CC $CF -fPIC -shared -fvisibility=hidden -I"$SRC" "$SRC/pmcp_teardown.c" "$SRC/td_core.c" -ldl -o "$I/pmcp-teardown.so" \
    && $CC $CF -fPIC -shared "$T/ipo/fake_airplay.c" -o "$I/libfakeairplay.so" \
    && $CC $CF -fPIC -shared -I"$T/ipo" "$T/ipo/fake_core.c" -L"$I" -Wl,--no-as-needed -lfakeairplay -ldl -o "$I/core.so" \
    && $CC $CF -I"$T/ipo" "$T/ipo/ipo_main.c" -ldl -o "$I/ipo_main" || { echo "FAILED build interposition test"; exit 1; }
echo "exports of the host build: $(nm -D --defined-only "$I/pmcp-teardown.so" | awk '$2 == "T" {print $3}' | tr '\n' ' ')"

run() { # mode, preload, off file
    rm -rf "$I/log-$1"; mkdir -p "$I/log-$1"
    LD_LIBRARY_PATH="$I" LD_PRELOAD="$2" PMCP_TEARDOWN_LOG_DIR="$I/log-$1" PMCP_TEARDOWN_OFF_FILE="$3" \
        timeout 30 "$I/ipo_main" "$1"
    rc=$?
    [ $rc = 0 ] && ok "ipo $1: program exit 0" || bad "ipo $1: program exit $rc"
}
L() { cat "$I/log-$1/dio-teardown.log" 2>/dev/null; }

run connected "$I/pmcp-teardown.so:$I/core.so" "$I/absent-off-file"
L connected | sed 's/^/        log: /'
[ "$(L connected | grep -c 'action=partial-skip')" = 1 ] && ok "ipo connected: partial teardown logged as partial-skip" \
    || bad "ipo connected: partial-skip line"
L connected | grep -q 'action=shutdown n=1 listen=0 conn=1 ' && ok "ipo connected: only core's accepted socket was shut (n=1 conn=1; the program's own listen/accept and core's closed listener are not tracked)" \
    || bad "ipo connected: shutdown n=1 conn=1 line"
[ "$(L connected | grep -c 'action=nothing-')" = 2 ] && ok "ipo connected: double teardown and NULL session shut nothing (the reader had already closed its fd)" \
    || bad "ipo connected: nothing-new lines"

run listen "$I/pmcp-teardown.so:$I/core.so" "$I/absent-off-file"
L listen | sed 's/^/        log: /'
L listen | grep -q 'action=shutdown n=1 listen=1 conn=0 ' && ok "ipo listen: core's listening socket was shut (listen=1)" \
    || bad "ipo listen: shutdown listen=1 line"

: > "$I/off-flag"
run off "$I/pmcp-teardown.so:$I/core.so" "$I/off-flag"
[ ! -e "$I/log-off/dio-teardown.log" ] && ok "ipo off: no log written with the off switch" || bad "ipo off: log written"

run nonext "$I/pmcp-teardown.so" "$I/absent-off-file"
L nonext | sed 's/^/        log: /'
[ "$(L nonext | grep -c 'action=next-missing')" = 2 ] && ok "ipo nonext: both calls logged as next-missing" \
    || bad "ipo nonext: next-missing lines"

rm -rf "$I/log-nodir"
LD_LIBRARY_PATH="$I" LD_PRELOAD="$I/pmcp-teardown.so:$I/core.so" PMCP_TEARDOWN_LOG_DIR="$I/log-nodir" \
    PMCP_TEARDOWN_OFF_FILE="$I/absent-off-file" timeout 30 "$I/ipo_main" connected > /dev/null
[ $? = 0 ] && [ ! -e "$I/log-nodir" ] && ok "ipo: no log directory: program fine, nothing created" \
    || bad "ipo: no log directory case"

echo "LINUX TESTS: $fail failed group(s)"
exit $fail
