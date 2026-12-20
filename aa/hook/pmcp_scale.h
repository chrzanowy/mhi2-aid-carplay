/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * pmcp "AID map scale" (AA gamma hook): the cluster stream's DPI from the ui settings page's file.
 * Contract with the CP session (2026-12-20; 70 % dropped by the user: too small): /mnt/persist/pmcp/AID_SCALE_AA holds one line "100",
 * "90" or "80" (LF or CRLF, nothing else; the ui writes "100" for 100 %, absent = 100 % too); DPI = round(conf DPI * percent / 100) = 138 / 124 / 110 for the 138 of
 * gal-hook-gamma.conf. Anything else (unreadable file, other values, blanks, more lines) = 100 %.
 * Read once per gal start, i.e. from the next phone connection. GAL_PMCP_SCALE_FILE overrides the path (host tests).
 */
#ifndef PMCP_SCALE_H
#define PMCP_SCALE_H
#define PMCP_SCALE_HIDDEN __attribute__((visibility("hidden")))
/* The percent the file asks for: 100 (file "100", absent or invalid), 90 or 80. *why: "absent", "invalid" or "file". */
PMCP_SCALE_HIDDEN unsigned pmcp_scale_percent(const char **why);
/* dpi * percent / 100, rounded half up; dpi unchanged at 100 or when dpi is 0. */
PMCP_SCALE_HIDDEN unsigned pmcp_scale_dpi(unsigned dpi, unsigned percent);
#endif
