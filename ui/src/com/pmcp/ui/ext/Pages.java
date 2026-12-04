/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui.ext;

/**
 * Opening an extension page from elsewhere in the HMI (e.g. the CarPlay OEM icon). Not an interface: pmcp-ui
 * implements it. Call it on the HMI thread.
 */
public final class Pages {
    private Pages() {
    }

    /**
     * Runs the onOpen of the entry of extension id, as if the driver tapped it. Returns false when that is not possible
     * now (pmcp-ui off, extension not attached or off, setup view not reachable); nothing changes then. In this
     * pmcp-ui build the setup view must already be built (attached); switching the HMI to it from another screen is
     * not done yet and returns false. The signature stays when that comes.
     */
    public static boolean open(String id) {
        try {
            return com.pmcp.ui.MenuHook.openExtension(id);
        } catch (Throwable error) {
            return false;
        }
    }
}
