/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui;

import de.vw.mib.view.internal.AbstractViewHandler;
import de.vw.mib.widgets.models.ViewModel;
import java.io.File;
import java.io.FileOutputStream;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.util.Hashtable;

/**
 * Entry points called from the factory AbstractViewHandler (ui/patcher/PatchMenuHook.java). Every view of the HMI
 * passes through them, so the work for a view that is not ours is one name compare (attach) or one empty-table test.
 * Each call site in the factory class is also wrapped in catch (Throwable) by the patcher: nothing from here, not even
 * a missing class, reaches the HMI.
 *
 *   init(boolean) start-> attach   (widget tree built, before the factory View.init; also after deinit -> init
 *                                    without a new setup, which the factory does on some screen-area paths)
 *   activate()    end  -> refresh
 *   deinit()      end  -> detach
 *   destroy()     end  -> detach
 *   fatalError()  start-> failure
 *
 * Switches: /ramdisk/pmcp-ui-off (RAM) keeps every view factory until the next start. A lifecycle error in our view
 * sets it; the page stays in the tree until the factory's own deinit/destroy, whose end hook detaches it, so the
 * factory teardown (clone destruction through our clone factory, listener deregistration) runs over a consistent tree.
 * GEM "Off ui" removes the package.
 */
public final class MenuHook {
    static final String VIEW_NAME = "SMI_SETUP_MAIN";
    static String offSwitch = "/ramdisk/pmcp-ui-off";
    static String root = "";
    /** The extension class looked up after attach (host tests use a second one for API 2). */
    static String extensionClass = ExtHost.CLASS_NAME;
    private static final Hashtable PAGES = new Hashtable();
    private static boolean disabled;
    /** Extension ids turned off by a Throwable: off until the next unit start (this HMI run). */
    private static final Hashtable EXT_OFF = new Hashtable();
    /** Pages.request: one pending request (any thread writes, the HMI thread acts in refresh). */
    private static final Object REQUEST_LOCK = new Object();
    private static String requestId;
    private static long requestAt;
    private static String lastResult = "";
    private static long lastLogAt;
    /** The handler of the view activated last (any view; HMI thread only). */
    private static AbstractViewHandler lastActive;

    private MenuHook() {
    }

    /** Host test only (TestUi): the rows of our page instead of the real ones. */
    static Setting[] settingsForTest;

    static Setting[] settings() {
        if (settingsForTest != null) {
            return settingsForTest;
        }
        return new Setting[] {new TrialSetting(root), new SpeedLimitSetting(root), new AidMapSetting(root),
                new RoadNameSetting(root), new AidTimeSetting(root), new AidScaleSetting(root, true),
                new AidScaleSetting(root, false)};
    }

    public static void attach(AbstractViewHandler handler) {
        try {
            if (disabled) {
                return;
            }
            ViewModel view = handler.getView();
            if (view == null || !VIEW_NAME.equals(view.get_name()) || PAGES.containsKey(handler)) {
                return;
            }
            if (new File(offSwitch).exists()) {
                UiLog.log("OFF_SWITCH present, view stays factory");
                return;
            }
            long started = System.currentTimeMillis();
            SettingsPage page = new SettingsPage(view, settings());
            page.attach();
            PAGES.put(handler, page);
            // extension point (API 1/2): after our entry exists, still before the factory View.init
            page.attachExtension(extensionClass);
            UiLog.log("ATTACH_MS", String.valueOf(System.currentTimeMillis() - started));
        } catch (Throwable error) {
            UiLog.log("ATTACH_FAILED view stays factory:", error);
        }
    }

    public static void refresh(AbstractViewHandler handler) {
        lastActive = handler;
        if (PAGES.isEmpty()) {
            return;
        }
        try {
            SettingsPage page = (SettingsPage) PAGES.get(handler);
            if (page != null) {
                page.activated();
                String id = takeRequest();
                if (id != null) {
                    UiLog.log(new StringBuffer("EXT_REQUEST id=").append(id).append(" result=")
                            .append(page.openExtension(id) ? "opened" : "not-opened").toString());
                }
            }
        } catch (Throwable error) {
            UiLog.log("REFRESH_FAILED", error);
        }
    }

    public static void detach(AbstractViewHandler handler) {
        if (PAGES.isEmpty()) {
            return;
        }
        try {
            SettingsPage page = (SettingsPage) PAGES.remove(handler);
            if (page != null) {
                page.detach();
            }
        } catch (Throwable error) {
            UiLog.log("DETACH_FAILED", error);
        }
    }

    /**
     * A lifecycle error in a view that has our page: no page again until the next start, and the stack in the log.
     * The page is NOT detached here: the factory fatalError only logs and the lifecycle goes on, and View.deInit must
     * still find our page, popup and entry clones (with our clone factory) in the tree. The end-of-deinit and
     * end-of-destroy hooks detach it as usual.
     */
    public static void failure(AbstractViewHandler handler, RuntimeException error) {
        try {
            if (PAGES.isEmpty() || !PAGES.containsKey(handler)) {
                return;
            }
            try {
                ((SettingsPage) PAGES.get(handler)).extensionFailure();
            } catch (Throwable ignored) {
                // the extension guards itself; our page goes off below either way
            }
            turnOff();
            StringWriter text = new StringWriter();
            error.printStackTrace(new PrintWriter(text));
            UiLog.log("VIEW_LIFECYCLE_FAILURE page off until restart:", text.toString());
        } catch (Throwable ignored) {
            // diagnostics only
        }
    }

    static boolean extensionOff(String id) {
        return EXT_OFF.containsKey(id);
    }

    static void setExtensionOff(String id) {
        EXT_OFF.put(id, id);
    }

    /** com.pmcp.ui.ext.Pages.request, any thread: record, then hand the view switch to the factory. */
    public static boolean requestExtension(String id) {
        String result;
        boolean ok = false;
        try {
            if (disabled || id == null || EXT_OFF.containsKey(id) || !extensionAttached(id)) {
                result = "refused";
            } else if (!ViewSwitch.available()) {
                result = "no-view-switch";
            } else {
                synchronized (REQUEST_LOCK) {
                    requestId = id;
                    requestAt = System.currentTimeMillis();
                }
                ok = ViewSwitch.toSetup();
                if (!ok) {
                    takeRequest();
                }
                result = ok ? "switching" : "switch-failed";
            }
        } catch (Throwable error) {
            result = String.valueOf(error);
            ok = false;
        }
        // the icon may be tapped every 2 s: a repeated refusal is logged at most once a minute
        long now = System.currentTimeMillis();
        boolean quiet;
        synchronized (REQUEST_LOCK) {
            quiet = !ok && result.equals(lastResult) && now - lastLogAt >= 0 && now - lastLogAt < 60000L;
            if (!quiet) {
                lastResult = result;
                lastLogAt = now;
            }
        }
        if (!quiet) {
            UiLog.log(new StringBuffer("EXT_REQUEST id=").append(id).append(" result=").append(result).toString());
        }
        return ok;
    }

    /** HMI thread (ViewSwitch): our setup view is the active one -> open the pending request's page at once. */
    static boolean openPendingInActiveSetup() {
        SettingsPage page = lastActive == null ? null : (SettingsPage) PAGES.get(lastActive);
        if (page == null) {
            return false;
        }
        String id = takeRequest();
        if (id != null) {
            UiLog.log(new StringBuffer("EXT_REQUEST id=").append(id).append(" result=")
                    .append(page.openExtension(id) ? "opened" : "not-opened").toString());
        }
        return true;
    }

    static void noteActiveForTest(AbstractViewHandler handler) {
        lastActive = handler;
    }

    /** The pending request if it is fresh (REQUEST_MS), cleared either way. */
    static String takeRequest() {
        synchronized (REQUEST_LOCK) {
            String id = requestId;
            long age = System.currentTimeMillis() - requestAt;
            requestId = null;
            return id != null && age >= 0 && age <= com.pmcp.ui.ext.Pages.REQUEST_MS ? id : null;
        }
    }

    private static boolean extensionAttached(String id) {
        java.util.Enumeration pages = PAGES.elements();
        while (pages.hasMoreElements()) {
            if (((SettingsPage) pages.nextElement()).hasExtension(id)) {
                return true;
            }
        }
        return false;
    }

    /** com.pmcp.ui.ext.Pages.open: the extension entry of an attached setup view, as if tapped. */
    public static boolean openExtension(String id) {
        try {
            if (disabled || id == null || PAGES.isEmpty()) {
                return false;
            }
            java.util.Enumeration pages = PAGES.elements();
            while (pages.hasMoreElements()) {
                if (((SettingsPage) pages.nextElement()).openExtension(id)) {
                    return true;
                }
            }
        } catch (Throwable error) {
            UiLog.log("EXT_PAGES_OPEN_FAILED", error);
        }
        return false;
    }

    /** No page in any view attached from now on, and none until the next unit start (the RAM off switch). */
    static void turnOff() {
        disabled = true;
        try {
            FileOutputStream marker = new FileOutputStream(offSwitch);
            marker.close();
        } catch (Throwable ignored) {
            // the flag above still holds for this HMI run
        }
    }

    // ---- host tests ----

    static int attachedCount() {
        return PAGES.size();
    }

    static SettingsPage pageOf(AbstractViewHandler handler) {
        return (SettingsPage) PAGES.get(handler);
    }

    static void resetForTest() {
        PAGES.clear();
        EXT_OFF.clear();
        lastActive = null;
        takeRequest();
        lastResult = "";
        disabled = false;
        extensionClass = ExtHost.CLASS_NAME;
        settingsForTest = null;
    }
}
