/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui;

import de.vw.mib.hmi.internal.ServiceManagerCommon;

/**
 * Opens the App-Connect setup view (SMI_SETUP_MAIN = Ssm_5458) for Pages.request, from any thread.
 *
 * Factory facts (MU1161 lsd.jar + statemachines.res, research 2026-12-04, work/re-hmi-switch):
 * - ServiceManagerCommon.hmiThreadInvoker (the datapool event dispatcher) queues a Runnable for the main dispatching
 *   thread, the one that runs the statemachine actions and the view handlers (factory use: SmJournals).
 * - The factory recipe to open SMI setup from another app (MirrorlinkActivity): model datapool int 19672 = 2, then
 *   HMI event 1234002012 broadcast; the SMI statemachine resets 19672 when it takes the setup branch.
 * Not tested in the car yet: if the SMI app is already on screen the content request may do nothing; the pending
 * request then expires (REQUEST_MS) and nothing else happens.
 */
final class ViewSwitch {
    static final int DP_SMI_ENTRY = 19672;
    static final int ENTRY_SETUP = 2;
    static final int EV_GOTO_SMI = 1234002012;

    private ViewSwitch() {
    }

    static boolean available() {
        try {
            return ServiceManagerCommon.hmiThreadInvoker != null && ServiceManagerCommon.modelDatapool != null
                    && ServiceManagerCommon.statemachineEventDispatcher != null;
        } catch (Throwable error) {
            return false;
        }
    }

    /** Any thread. true when the work was queued for the HMI thread. */
    static boolean toSetup() {
        try {
            ServiceManagerCommon.hmiThreadInvoker.invoke(new OnHmiThread());
            return true;
        } catch (Throwable error) {
            UiLog.log("EXT_REQUEST invoke failed:", error);
            return false;
        }
    }

    /** On the HMI thread: our setup view already active -> open at once; else ask the factory for SMI setup. */
    private static final class OnHmiThread implements Runnable {
        public void run() {
            try {
                if (MenuHook.openPendingInActiveSetup()) {
                    return;
                }
                ServiceManagerCommon.modelDatapool.setInteger(DP_SMI_ENTRY, ENTRY_SETUP);
                ServiceManagerCommon.statemachineEventDispatcher.createAndSubmitHMIEvent(null, null, EV_GOTO_SMI);
                UiLog.log("EXT_REQUEST switching to SMI setup");
            } catch (Throwable error) {
                MenuHook.takeRequest();
                UiLog.log("EXT_REQUEST switch failed:", error);
            }
        }
    }
}
