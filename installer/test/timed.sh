#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# timed.sh TIMESFILE CMD...: runs CMD (a single-shell run_tests.sh), its output unchanged on stdout; TIMESFILE gets one
# line "ID SECONDS" per section, from header line "[ID] ..." to the next header (or the end). release_tests.sh uses the
# result (section-times.txt) to balance its run_tests groups. Exit status = CMD's.
tf=${1:?times file}; shift
: > "$tf"
"$@" 2>&1 | {
    prev=""; t=$SECONDS
    while IFS= read -r l; do
        printf '%s\n' "$l"
        case "$l" in
            "["[0-9a-z]*"] "*)
                [ -n "$prev" ] && echo "$prev $((SECONDS - t))" >> "$tf"
                prev=${l%%]*}; prev=${prev#[}; t=$SECONDS ;;
            "FAILED CHECKS: "*)
                [ -n "$prev" ] && echo "$prev $((SECONDS - t))" >> "$tf"; prev="" ;;
        esac
    done
    [ -n "$prev" ] && echo "$prev $((SECONDS - t))" >> "$tf"
}
exit "${PIPESTATUS[0]}"
