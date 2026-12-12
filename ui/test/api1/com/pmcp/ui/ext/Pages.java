/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui.ext;

/**
 * Opening an extension page from elsewhere in the HMI (e.g. the CarPlay OEM icon). Not an interface: pmcp-ui
 * implements it.
 */
public final class Pages {
    /** A request not acted on within this many ms is dropped. */
    public static final int REQUEST_MS = 10000;

    private Pages() {
    }

    /**
     * Any thread. Only records a request to open the page of extension id (synchronized, no widget call; one log line). pmcp-ui
     * acts on it on the HMI thread: it switches the HMI to the App-Connect setup view when needed and runs the entry's
     * onOpen once that view is active. The latest request wins; one not acted on within REQUEST_MS is dropped. Returns
     * false when it cannot work now (pmcp-ui off, no extension with this id attached and on, no way to switch the
     * view); log only then. The outcome is logged in pmcp-ui.log as "EXT_REQUEST id=... result=...".
     */
    public static boolean request(String id) {
        try {
            return com.pmcp.ui.MenuHook.requestExtension(id);
        } catch (Throwable error) {
            return false;
        }
    }

    /**
     * HMI thread only. Runs the onOpen of the entry of extension id, as if the driver tapped it. Returns false when that
     * is not possible now (pmcp-ui off, extension not attached or off); nothing changes then. It does not switch views.
     */
    public static boolean open(String id) {
        try {
            return com.pmcp.ui.MenuHook.openExtension(id);
        } catch (Throwable error) {
            return false;
        }
    }
}
