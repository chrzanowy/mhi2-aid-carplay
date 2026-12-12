/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui.ext;

/**
 * What pmcp-ui offers an extension. Valid from MenuExtension.attach until MenuExtension.detach.
 *
 * API versions: an extension says which one it was written for in MenuExtension.apiVersion(); pmcp-ui accepts API
 * (1) and API_2 (2) and skips any other value. API 2 only adds to API 1 (nothing of API 1 changes, an API 1
 * extension keeps the API 1 limits and behaviour): with apiVersion() == API_2, the Page from openPage is also a
 * Page2 (cast it), a page takes up to Page2.MAX_ROWS_2 rows in a scrolling native list, and a popup up to
 * Page2.MAX_CHOICES_2 items.
 */
public interface MenuHost {
    /** API 1. Kept at 1: an extension compiled with "return MenuHost.API" stays an API 1 extension. */
    int API = 1;

    /** API 2 (scrolling pages, Page2). Return this from MenuExtension.apiVersion() to get it. */
    int API_2 = 2;

    /** Adds one entry to the App-Connect setup list (API 1: the first call only; later calls return null).
     *  onOpen runs when the driver taps it; call openPage there. */
    Entry addEntry(String label, String value, Runnable onOpen);

    /** Shows the extension page with this title and no rows; on an open page it replaces the content (in-app
     *  navigation) and scrolls back to the top. Returns null when no page can be shown (view not shown, extension
     *  off). API 2: the result is a Page2. */
    Page openPage(String title);

    /** false in API 1: there is no dispatcher; work is done only inside the callbacks. */
    boolean canPost();

    /** Runs nothing in API 1. */
    void post(Runnable r);

    /** One line in pmcp-ui's log (/mnt/ota/pmcp/logs/pmcp-ui.log), prefixed with "ext <id>: ". */
    void log(String line);
}
