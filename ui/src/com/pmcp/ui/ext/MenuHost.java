/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui.ext;

/** What pmcp-ui offers an extension. Valid from MenuExtension.attach until MenuExtension.detach. */
public interface MenuHost {
    /** The API of these interfaces. Changes only together with a new package of interfaces. */
    int API = 1;

    /** Adds one entry to the App-Connect setup list (API 1: the first call only; later calls return null).
     *  onOpen runs when the driver taps it; call openPage there. */
    Entry addEntry(String label, String value, Runnable onOpen);

    /** Shows the extension page with this title and no rows; on an open page it replaces the content (in-app
     *  navigation). Returns null when no page can be shown (view not shown, extension off). */
    Page openPage(String title);

    /** false in API 1: there is no dispatcher; work is done only inside the callbacks. */
    boolean canPost();

    /** Runs nothing in API 1. */
    void post(Runnable r);

    /** One line in pmcp-ui's log (/mnt/ota/pmcp/logs/pmcp-ui.log), prefixed with "ext <id>: ". */
    void log(String line);
}
