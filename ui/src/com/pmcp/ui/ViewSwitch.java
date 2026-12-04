/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui;

/**
 * Switches the factory HMI to the App-Connect setup view (SMI_SETUP_MAIN) from any thread. Not proven yet on this
 * firmware: available() is false and Pages.request answers false (the caller logs only).
 */
final class ViewSwitch {
    private ViewSwitch() {
    }

    static boolean available() {
        return false;
    }

    /** Any thread. true when the switch was handed to the factory. */
    static boolean toSetup() {
        return false;
    }
}
