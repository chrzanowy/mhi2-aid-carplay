/* SPDX-License-Identifier: GPL-3.0-or-later. Host test, never installed on the unit. */
package com.pmcp.ui;

import de.vw.mib.widgets.Button;
import de.vw.mib.widgets.CommonImage;
import de.vw.mib.widgets.Container;
import de.vw.mib.widgets.DropDown;
import de.vw.mib.widgets.DropDownButton;
import de.vw.mib.widgets.InactiveArea;
import de.vw.mib.widgets.ListItem;
import de.vw.mib.widgets.Scrollbar;
import de.vw.mib.widgets.TextArea;
import de.vw.mib.widgets.View;
import de.vw.mib.widgets.WidgetList;
import de.vw.mib.widgets.interfaces.WidgetCloneFactory;
import de.vw.mib.widgets.interfaces.WidgetCloneable;
import de.vw.mib.widgets.models.ContainerModel;
import de.vw.mib.widgets.models.TemplateListModel;
import de.vw.mib.widgets.models.WidgetModel;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;

/**
 * Host tests of package ui with the factory MU1161 classes (converted lsd.jar) and the patched AbstractViewHandler:
 * the speed-limit file rules (same bytes and conditions as pmcp.sh), and the page on a widget tree built from real
 * factory widget classes shaped like SMI_SETUP_MAIN, driven through the patched lifecycle methods.
 */
public final class TestUi {
    static int checks;
    static Path tmp;

    public static void main(String[] args) throws Exception {
        tmp = Files.createTempDirectory("pmcp-ui-test");
        UiLog.path = tmp.resolve("ui.log").toString();
        HostRuntime.installServices();
        speedLimitFile();
        speedLimitRules();
        pageLifecycle();
        missingDonorKeepsFactory();
        otherViewsUntouched();
        offSwitchAndFailure();
        trialSave();
        aidMap();
        roadName();
        aidTime();
        aidScale();
        uiLogRules();
        extensionPoint();
        scrollingOwnPage();
        extensionApi2();
        extensionApi1Limits();
        extensionApi2NoRoom();
        noScrollbarDonor();
        System.out.println("UI_HOST_PASS " + checks);
    }

    // ---------------------------------------------------------------- log rules (/mnt/ota/pmcp/logs, 32 KB, no mkdir -p)

    static void uiLogRules() throws Exception {
        String saved = UiLog.path;
        Path dir = tmp.resolve("uilog");
        Files.createDirectories(dir);
        Path log = dir.resolve("logs/pmcp-ui.log");
        UiLog.path = log.toString();
        UiLog.log("FIRST line");
        check(Files.isDirectory(dir.resolve("logs")) && bytes(log).equals("FIRST line\n"), "ui log: logs directory made under an existing parent");
        for (int i = 0; i < 2000; i++) {
            UiLog.log("FILL", Integer.toString(i));
        }
        long cur = Files.size(log), old = Files.size(Path.of(UiLog.path + ".1"));
        check(old > UiLog.MAX_BYTES - 100 && old <= UiLog.MAX_BYTES && cur <= UiLog.MAX_BYTES, "ui log: rotated, file + .1 at most 32 KB");
        Files.write(log, new byte[UiLog.MAX_BYTES - 5]);
        UiLog.path = new String(log.toString());   // a new start: size read back from the file
        UiLog.log("AFTER restart");
        check(Files.size(Path.of(UiLog.path + ".1")) == UiLog.MAX_BYTES - 5 && bytes(log).equals("AFTER restart\n"),
            "ui log: file of an earlier start counts towards the cap");
        Path none = tmp.resolve("uilog-none");
        UiLog.path = none.resolve("logs/pmcp-ui.log").toString();
        UiLog.log("LOST line");
        check(!Files.exists(none), "ui log: no /mnt/ota/pmcp -> nothing created, silent");
        UiLog.path = saved;
    }

    // ---------------------------------------------------------------- extension point API 1 (fake com.wlcp.hmi.SettingsEntry)

    static void extensionPoint() throws Exception {
        com.wlcp.hmi.SettingsEntry.mode = 1;
        try {
            hookEnv("ext");
            Tree t = tree("SMI_SETUP_MAIN", 1280, 640, true);
            Object handler = HostRuntime.createdHandler(t.view);
            start(handler);
            SettingsPage page = MenuHook.pageOf((de.vw.mib.view.internal.AbstractViewHandler) handler);
            WidgetModel[] lc = t.list.getChildren();
            check(com.wlcp.hmi.SettingsEntry.attaches == 1, "ext: attached once");
            check(page.rowSlots() == 6 && page.choiceSlots() == 6 && readLog().indexOf("ext wlcp api 1") >= 0,
                "ext: API 1 consumer (compiled against the API 1 interfaces) gets API 1 slots");
            check(lc.length == 4 && lc[2] == page.entry() && lc[3] == page.extEntry(), "ext: entry after ours");
            check(com.wlcp.hmi.SettingsEntry.calls.toString().indexOf("second-entry=true") >= 0, "ext: API 1 = one entry");
            WidgetCloneFactory cf = ((TemplateListModel) t.list).getWidgetCloneFactory();
            int before = page.listenerCount();
            WidgetCloneable clone = cf.createWidgetCloneable((WidgetCloneable) page.extEntry());
            check(clone != null && clone != page.extEntry() && page.listenerCount() == before + 1, "ext: entry clone with listener");
            cf.destroyWidgetCloneable(clone);
            check(page.listenerCount() == before, "ext: destroyed entry clone drops its listener");
            HostRuntime.call(handler, "activate");
            check(com.wlcp.hmi.SettingsEntry.refreshes == 1, "ext: refresh on activate");

            page.action(SettingsPage.ACTION_EXT_OPEN);
            check(page.isPageVisible() && "Wireless CarPlay".equals(page.titleText()), "ext: page open with its title");
            check("Status".equals(page.rowName(0)) && "Connected".equals(page.rowValue(0)) && page.rowVisible(2)
                && !page.rowVisible(3) && !page.rowVisible(5), "ext: three rows shown, the others hidden");
            page.action(SettingsPage.ACTION_ROW);
            check(!page.isPopupVisible(), "ext: TEXT row does nothing");
            page.action(SettingsPage.ACTION_ROW + 2);
            check(page.isPopupVisible(), "ext: CHOICE row opens the popup");
            page.action(SettingsPage.ACTION_CHOICE + 1);
            check(!page.isPopupVisible() && com.wlcp.hmi.SettingsEntry.chosen == 1 && "Off".equals(page.rowValue(2)),
                "ext: chosen(1), popup closed, row value updated");
            page.action(SettingsPage.ACTION_ROW + 1);
            check(page.isPopupVisible() && page.noteText().startsWith("Forget"), "ext: confirm popup with its text");
            page.action(SettingsPage.ACTION_DISMISS);
            check(!page.isPopupVisible() && com.wlcp.hmi.SettingsEntry.oks == 0, "ext: outside tap = no ok");
            page.action(SettingsPage.ACTION_ROW + 1);
            page.action(SettingsPage.ACTION_CHOICE + 1);
            check(com.wlcp.hmi.SettingsEntry.oks == 0, "ext: cancel = no ok");
            page.action(SettingsPage.ACTION_ROW + 1);
            page.action(SettingsPage.ACTION_CHOICE);
            check(com.wlcp.hmi.SettingsEntry.oks == 1 && "".equals(page.noteText()), "ext: ok runs onOk once");
            page.action(SettingsPage.ACTION_BACK);
            check(!page.isPageVisible() && com.wlcp.hmi.SettingsEntry.calls.toString().indexOf("back;") >= 0,
                "ext: back goes to its handler, which closes the page");
            check(!com.pmcp.ui.ext.Pages.request("other") && bytes(Path.of(UiLog.path)).indexOf("EXT_REQUEST id=other result=refused") >= 0,
                "ext: Pages.request of an unknown id refused");
            check(!com.pmcp.ui.ext.Pages.request("wlcp") && bytes(Path.of(UiLog.path)).indexOf("EXT_REQUEST id=wlcp result=no-view-switch") >= 0
                && MenuHook.takeRequest() == null, "ext: Pages.request without a view switch: false, nothing pending");
            // with the factory services (fakes): queued for the HMI thread; our view active -> page at once,
            // another view active -> datapool 19672=2 + HMI event 1234002012, then our activate opens it
            final java.util.List<Runnable> queue = new java.util.ArrayList<>();
            final java.util.List<String> fired = new java.util.ArrayList<>();
            de.vw.mib.hmi.internal.ServiceManagerCommon.hmiThreadInvoker = queue::add;
            de.vw.mib.hmi.internal.ServiceManagerCommon.modelDatapool = (de.vw.mib.datapool.ModelDatapool) java.lang.reflect.Proxy
                .newProxyInstance(TestUi.class.getClassLoader(), new Class<?>[] {de.vw.mib.datapool.ModelDatapool.class},
                    (o, m, a) -> { fired.add(m.getName() + java.util.Arrays.toString(a)); return null; });
            de.vw.mib.hmi.internal.ServiceManagerCommon.statemachineEventDispatcher = (de.vw.mib.event.dispatcher.StatemachineEventDispatcher)
                java.lang.reflect.Proxy.newProxyInstance(TestUi.class.getClassLoader(),
                    new Class<?>[] {de.vw.mib.event.dispatcher.StatemachineEventDispatcher.class},
                    (o, m, a) -> { fired.add(m.getName() + java.util.Arrays.toString(a)); return null; });
            try {
                check(com.pmcp.ui.ext.Pages.request("wlcp") && queue.size() == 1 && !page.isPageVisible(),
                    "ext: request queued for the HMI thread, nothing drawn on the caller's thread");
                queue.remove(0).run();
                check(page.isPageVisible() && fired.isEmpty(), "ext: our view active -> page opened at once, no switch");
                page.action(SettingsPage.ACTION_BACK);
                MenuHook.noteActiveForTest(null);
                check(com.pmcp.ui.ext.Pages.request("wlcp"), "ext: request from another view");
                queue.remove(0).run();
                check(fired.size() == 2 && fired.get(0).equals("setInteger[19672, 2]")
                    && fired.get(1).equals("createAndSubmitHMIEvent[null, null, 1234002012]") && !page.isPageVisible(),
                    "ext: another view -> SMI setup requested: " + fired);
                HostRuntime.setLifeCycle(handler, 3);
                HostRuntime.call(handler, "activate");
                check(page.isPageVisible() && "Wireless CarPlay".equals(page.titleText()),
                    "ext: the setup view's activate opens the requested page");
                page.action(SettingsPage.ACTION_BACK);
                check(MenuHook.takeRequest() == null, "ext: request used once");
            } finally {
                de.vw.mib.hmi.internal.ServiceManagerCommon.hmiThreadInvoker = null;
                de.vw.mib.hmi.internal.ServiceManagerCommon.modelDatapool = null;
                de.vw.mib.hmi.internal.ServiceManagerCommon.statemachineEventDispatcher = null;
            }
            check(com.pmcp.ui.ext.Pages.open("wlcp") && page.isPageVisible(), "ext: Pages.open opens the page");
            page.action(SettingsPage.ACTION_BACK);
            check(!com.pmcp.ui.ext.Pages.open("other") && !page.isPageVisible(), "ext: Pages.open of another id: false");
            // our own page still has its six rows
            page.action(SettingsPage.ACTION_OPEN);
            check(page.isPageVisible() && page.rowVisible(5) && "Off".equals(page.rowValue(1))
                && SettingsPage.ENTRY_TEXT.equals(page.titleText()), "ext: our page unchanged");
            page.action(SettingsPage.ACTION_BACK);
            // deinit: the extension's detach first, then the factory state
            HostRuntime.setLifeCycle(handler, 3);
            HostRuntime.call(handler, "deinit");
            check(com.wlcp.hmi.SettingsEntry.detaches == 1, "ext: detach on deinit");
            factoryState(t, "ext: after deinit");

            // a Throwable from the extension: off until restart, entry gone, our page fine
            com.wlcp.hmi.SettingsEntry.mode = 2;
            HostRuntime.setLifeCycle(handler, 2);
            HostRuntime.init(handler);
            page = MenuHook.pageOf((de.vw.mib.view.internal.AbstractViewHandler) handler);
            HostRuntime.call(handler, "activate");
            page.action(SettingsPage.ACTION_EXT_OPEN);
            page.action(SettingsPage.ACTION_ROW + 1);
            String log = bytes(Path.of(UiLog.path));
            check(!page.isPageVisible() && page.extEntry() == null && t.list.getChildren().length == 3
                && log.indexOf("ext wlcp off: java.lang.IllegalStateException: boom") >= 0, "ext: throw -> off, entry gone, logged");
            page.action(SettingsPage.ACTION_EXT_OPEN);
            check(!page.isPageVisible() && !com.pmcp.ui.ext.Pages.open("wlcp"), "ext: nothing of it runs after off");
            page.action(SettingsPage.ACTION_OPEN);
            check(page.isPageVisible() && "Off".equals(page.rowValue(1)), "ext: our page still works");
            int attaches = com.wlcp.hmi.SettingsEntry.attaches;
            HostRuntime.setLifeCycle(handler, 3);
            HostRuntime.call(handler, "deinit");
            factoryState(t, "ext: deinit after off");
            HostRuntime.setLifeCycle(handler, 2);
            HostRuntime.init(handler);
            check(com.wlcp.hmi.SettingsEntry.attaches == attaches && t.list.getChildren().length == 3,
                "ext: stays off until restart");
            HostRuntime.setLifeCycle(handler, 3);
            HostRuntime.call(handler, "deinit");
            factoryState(t, "ext: final deinit");
        } finally {
            com.wlcp.hmi.SettingsEntry.mode = 0;
            MenuHook.resetForTest();
        }
    }

    // ---------------------------------------------------------------- scrolling rows (more than 6 rows, rotary, popup)

    static final class FakeSetting extends Setting {
        final String name;
        final int choices;
        int saved;

        FakeSetting(String name, int choices, int saved) {
            this.name = name;
            this.choices = choices;
            this.saved = saved;
        }

        String label() { return name; }
        int count() { return choices; }
        String choice(int i) { return "Value " + (i + 1); }
        int current() { return saved; }
        String invalidText() { return "?"; }
        String blocked(int i) { return null; }
        String select(int i) { saved = i; return "Saved " + (i + 1) + "."; }
        String hint() { return null; }
    }

    /** The host view is never shown by a display manager: make it visible and enabled as the active view is. */
    static void showView(Tree t) {
        t.view.set_availableInVariant(true);
        t.view.set_visible(true);
        t.view.set_enabled(true);
    }

    static void rotary(SettingsPage page, String event, int times) {
        for (int i = 0; i < times; i++) {
            check(page.rotary(event), "rotary " + event + " consumed");
        }
    }

    static void scrollingOwnPage() throws Exception {
        hookEnv("scroll");
        FakeSetting[] rows = new FakeSetting[12];
        for (int i = 0; i < rows.length; i++) {
            rows[i] = new FakeSetting("Row " + (i + 1), i == 7 ? 10 : 3, i == 7 ? 8 : 0);
        }
        MenuHook.settingsForTest = rows;
        try {
            Tree t = tree("SMI_SETUP_MAIN", 1280, 640, true);
            Object handler = HostRuntime.createdHandler(t.view);
            start(handler);
            SettingsPage page = MenuHook.pageOf((de.vw.mib.view.internal.AbstractViewHandler) handler);
            check(page != null && page.rowSlots() == 12 && page.choiceSlots() == 10, "12 rows: 12 row slots, 10 popup slots");
            HostRuntime.call(handler, "activate");
            showView(t);
            check(!page.rotary("selectNext"), "rotary: nothing while the page is closed");
            page.action(SettingsPage.ACTION_OPEN);
            WidgetList list = page.rowList();
            check(page.rowVisible(11) && "Row 12".equals(page.rowName(11)) && "Value 1".equals(page.rowValue(11)), "row 12 drawn");
            check(list.get_height() == SettingsPage.SCROLL_HEIGHT && list.get_itemCount() == 12
                && list.getMaximum() == 12 * SettingsPage.ROW_PITCH - SettingsPage.SCROLL_HEIGHT,
                "12 rows: 429 px viewport over 12 items of 91 px, range " + list.getMaximum());
            check(list.getViewport().y == 0 && page.noteVisible(), "opens at the top, note line under the list");
            Scrollbar bar = (Scrollbar) page.scrollbar();
            check(bar != null && bar != t.scrollbar && bar.get_adjustableWidgetRef() == list && bar.getAbsX() == 1240
                && bar.getAbsY() == SettingsPage.PANEL_Y && bar.get_height() == SettingsPage.SCROLL_HEIGHT
                && bar.getParent().is_visible(), "scroll bar: factory clone bound to our list, shown next to it");
            check(t.scrollbar.get_adjustableWidgetRef() == t.list, "factory scroll bar untouched");

            // rotary: the first step focuses row 1, then row by row, the focused row scrolled into view
            rotary(page, "selectNext", 1);
            check(list.get_selectedIndex() == 0 && list.getViewport().y == 0, "rotary: first step focuses row 1");
            rotary(page, "selectNext", 11);
            check(list.get_selectedIndex() == 11 && list.getViewport().y == list.getMaximum()
                && list.getLastFullyVisibleIndex() == 11, "rotary down: row 12 focused and fully in view, y=" + list.getViewport().y);
            check(bar.getValue() == list.getValue() && bar.getMaximum() == list.getMaximum(), "scroll bar follows the list");
            rotary(page, "selectPrevious", 11);
            check(list.get_selectedIndex() == 0 && list.getViewport().y == 0, "rotary up: row 1 focused, back at the top");
            rotary(page, "selectNext", 7);
            int fourth = list.getFirstFullyVisibleIndex();
            check(list.get_selectedIndex() == 7 && fourth > 0 && fourth <= 7 && list.getLastFullyVisibleIndex() >= 7,
                "rotary: row 8 focused and in view");
            // rotary press on the focused row: its popup (10 choices, the 9th current)
            check(page.rotary("press"), "rotary press consumed");
            page.rotary("release");
            check(page.isPopupVisible() && readLog().indexOf("CHOICES_OPEN row=7 current=8") >= 0, "rotary press opens the focused row");
            WidgetList choices = page.choiceList();
            check(choices.get_height() == 6 * SettingsPage.ROW_PITCH + 3 && choices.get_itemCount() == 10 && choices.getMaximum() > 0
                && choices.getViewport().y > 0 && choices.getLastFullyVisibleIndex() >= 8,
                "popup with 10 choices: 6 shown, scrolled to the current one, y=" + choices.getViewport().y);
            check("Value 10".equals(page.choiceText(9)) && page.choiceText(10) == null, "popup: ten items, the rest hidden");
            check(page.rotary("selectNext") && choices.get_selectedIndex() == 9, "rotary in the popup: focus to item 10");
            page.rotary("press");
            page.rotary("release");
            check(!page.isPopupVisible() && rows[7].saved == 9 && "Value 10".equals(page.rowValue(7)), "rotary press picks item 10");
            // touch path: a tap on the 7th item (beyond the six that fit)
            page.action(SettingsPage.ACTION_ROW + 7);
            page.action(SettingsPage.ACTION_CHOICE + 6);
            check(rows[7].saved == 6 && "Value 7".equals(page.rowValue(7)), "tap on item 7 of the popup");
            page.action(SettingsPage.ACTION_ROW + 11);
            page.action(SettingsPage.ACTION_CHOICE + 2);
            check(rows[11].saved == 2 && "Value 3".equals(page.rowValue(11)), "tap on row 12 and its third item");
            page.action(SettingsPage.ACTION_BACK);
            page.action(SettingsPage.ACTION_OPEN);
            // in rotary mode a factory list always has a focused item: the first one again (-1 in touch mode)
            check(list.getViewport().y == 0 && list.get_selectedIndex() <= 0, "reopened at the top, focus on row 1 at most: y=" + list.getViewport().y + " sel=" + list.get_selectedIndex());
            page.action(SettingsPage.ACTION_BACK);
            HostRuntime.setLifeCycle(handler, 3);
            HostRuntime.call(handler, "deinit");
            factoryState(t, "12 rows: after deinit");
            check(t.scrollbar.get_adjustableWidgetRef() == t.list, "12 rows: factory scroll bar still bound to the factory list");
        } finally {
            MenuHook.resetForTest();
        }
    }

    static void extensionApi2() throws Exception {
        hookEnv("ext2");
        MenuHook.extensionClass = "com.wlcp.hmi.ConsentListEntry";
        com.wlcp.hmi.ConsentListEntry.api = com.pmcp.ui.ext.MenuHost.API_2;
        com.wlcp.hmi.ConsentListEntry.rowsAsked = 12;
        try {
            Tree t = tree("SMI_SETUP_MAIN", 1280, 640, true);
            Object handler = HostRuntime.createdHandler(t.view);
            start(handler);
            SettingsPage page = MenuHook.pageOf((de.vw.mib.view.internal.AbstractViewHandler) handler);
            check(page.rowSlots() == SettingsPage.MAX_ROWS && page.choiceSlots() == SettingsPage.MAX_CHOICES,
                "api 2: 24 row and 16 popup slots made before View.init");
            check(page.extEntry() != null && readLog().indexOf("ext consent api 2") >= 0, "api 2: entry added, logged");
            HostRuntime.call(handler, "activate");
            showView(t);
            page.action(SettingsPage.ACTION_OPEN);
            WidgetList list = page.rowList();
            check(page.rowVisible(5) && !page.rowVisible(6) && list.get_height() == SettingsPage.SCROLL_HEIGHT
                && list.getMaximum() > 0 && page.noteVisible(), "api 2: our own six rows unchanged, scrolling, note shown");
            page.action(SettingsPage.ACTION_BACK);

            page.action(SettingsPage.ACTION_EXT_OPEN);
            check(com.wlcp.hmi.ConsentListEntry.page != null, "api 2: openPage gives a Page2");
            check(com.wlcp.hmi.ConsentListEntry.rows[11] != null && com.wlcp.hmi.ConsentListEntry.extra != null,
                "api 2: rows 1-13 accepted");
            check(page.rowVisible(12) && !page.rowVisible(13) && "Phone 12".equals(page.rowName(11)) && "over".equals(page.rowName(12))
                && list.get_height() == SettingsPage.SCROLL_HEIGHT && list.get_itemCount() == 13, "api 2: 13 rows in a scrolling list");
            int focus = list.get_selectedIndex();
            com.wlcp.hmi.ConsentListEntry.page.reveal(com.wlcp.hmi.ConsentListEntry.rows[11]);
            check(list.getLastFullyVisibleIndex() == 11 && list.getViewport().y > 0 && list.get_selectedIndex() == focus,
                "reveal: row 12 at the bottom edge, focus unchanged, y=" + list.getViewport().y);
            int y = list.getViewport().y;
            com.wlcp.hmi.ConsentListEntry.page.reveal(com.wlcp.hmi.ConsentListEntry.rows[10]);
            check(list.getViewport().y == y, "reveal: a row already in view does not scroll");
            com.wlcp.hmi.ConsentListEntry.page.reveal(com.wlcp.hmi.ConsentListEntry.rows[0]);
            check(list.getViewport().y == 0, "reveal: row 1 back at the top");
            page.action(SettingsPage.ACTION_ROW + 11);
            WidgetList choices = page.choiceList();
            check(page.isPopupVisible() && "Choice 14".equals(page.choiceText(13)) && page.choiceText(14) == null
                && choices.get_itemCount() == 14 && choices.get_height() == 6 * SettingsPage.ROW_PITCH + 3
                && choices.getLastFullyVisibleIndex() >= 10, "api 2: popup with 14 items, current one in view");
            page.action(SettingsPage.ACTION_CHOICE + 13);
            check(!page.isPopupVisible() && com.wlcp.hmi.ConsentListEntry.chosenRow == 11 && com.wlcp.hmi.ConsentListEntry.chosen == 13
                && "Choice 14".equals(page.rowValue(11)), "api 2: item 14 chosen, row updated");
            page.action(SettingsPage.ACTION_ROW);
            check(!page.isPopupVisible() && com.wlcp.hmi.ConsentListEntry.presses == 1, "api 2: TEXT row does nothing");

            // in-app navigation to a full page: 24 rows, the 25th refused, back at the top
            rotary(page, "selectNext", 5);
            com.wlcp.hmi.ConsentListEntry.rowsAsked = 24;
            page.action(SettingsPage.ACTION_EXT_OPEN);
            check(com.wlcp.hmi.ConsentListEntry.rows[23] != null && com.wlcp.hmi.ConsentListEntry.extra == null
                && page.rowVisible(23) && list.get_itemCount() == 24, "api 2: 24 rows, the 25th refused");
            check(list.getViewport().y == 0 && list.get_selectedIndex() <= 0, "api 2: new page content starts at the top");
            rotary(page, "selectNext", 24);
            check(list.get_selectedIndex() == 23 && list.getLastFullyVisibleIndex() == 23 && list.getViewport().y == list.getMaximum(),
                "api 2: rotary reaches row 24");
            page.action(SettingsPage.ACTION_BACK);
            check(!page.isPageVisible(), "api 2: back closes the page");
            HostRuntime.setLifeCycle(handler, 3);
            HostRuntime.call(handler, "deinit");
            factoryState(t, "api 2: after deinit");
        } finally {
            com.wlcp.hmi.ConsentListEntry.api = com.pmcp.ui.ext.MenuHost.API_2;
            com.wlcp.hmi.ConsentListEntry.rowsAsked = 12;
            MenuHook.resetForTest();
        }
    }

    /** The same consumer declaring API 1 keeps every API 1 limit, although the page object is the same. */
    static void extensionApi1Limits() throws Exception {
        hookEnv("ext1limits");
        MenuHook.extensionClass = "com.wlcp.hmi.ConsentListEntry";
        com.wlcp.hmi.ConsentListEntry.api = com.pmcp.ui.ext.MenuHost.API;
        com.wlcp.hmi.ConsentListEntry.rowsAsked = 12;
        try {
            Tree t = tree("SMI_SETUP_MAIN", 1280, 640, true);
            Object handler = HostRuntime.createdHandler(t.view);
            start(handler);
            SettingsPage page = MenuHook.pageOf((de.vw.mib.view.internal.AbstractViewHandler) handler);
            check(page.rowSlots() == 6 && page.choiceSlots() == 6 && readLog().indexOf("ext consent api 1") >= 0,
                "api 1: no extra slots");
            boolean refused;
            try {
                page.growSlots(24, 16);
                refused = false;
            } catch (IllegalStateException expected) {
                refused = true;
            }
            check(refused && page.rowSlots() == 6, "slots cannot grow after attach (the list registered its items)");
            HostRuntime.call(handler, "activate");
            page.action(SettingsPage.ACTION_EXT_OPEN);
            WidgetList list = page.rowList();
            check(com.wlcp.hmi.ConsentListEntry.rows[5] != null && com.wlcp.hmi.ConsentListEntry.rows[6] == null
                && com.wlcp.hmi.ConsentListEntry.extra == null, "api 1: six rows, the seventh refused");
            check(page.rowVisible(5) && !page.rowVisible(6) && list.get_height() == 6 * SettingsPage.ROW_PITCH && list.getMaximum() == 0
                && !page.noteVisible(), "api 1: six rows as before (no scrolling, no room for the note)");
            page.action(SettingsPage.ACTION_ROW + 5);
            check(page.isPopupVisible() && "Choice 6".equals(page.choiceText(5)) && page.choiceText(6) == null
                && page.choiceList().getMaximum() == 0, "api 1: popup cut at six items");
            page.action(SettingsPage.ACTION_DISMISS);
            page.action(SettingsPage.ACTION_BACK);
            HostRuntime.setLifeCycle(handler, 3);
            HostRuntime.call(handler, "deinit");
            factoryState(t, "api 1 limits: after deinit");
        } finally {
            com.wlcp.hmi.ConsentListEntry.api = com.pmcp.ui.ext.MenuHost.API_2;
            MenuHook.resetForTest();
        }
    }

    /** No room for API 2 (any Throwable while growing the slots): the extension stays, on the API 1 limits. */
    static void extensionApi2NoRoom() throws Exception {
        hookEnv("ext2fail");
        MenuHook.extensionClass = "com.wlcp.hmi.ConsentListEntry";
        com.wlcp.hmi.ConsentListEntry.api = com.pmcp.ui.ext.MenuHost.API_2;
        com.wlcp.hmi.ConsentListEntry.rowsAsked = 12;
        SettingsPage.failGrowForTest = true;
        try {
            Tree t = tree("SMI_SETUP_MAIN", 1280, 640, true);
            Object handler = HostRuntime.createdHandler(t.view);
            start(handler);
            SettingsPage page = MenuHook.pageOf((de.vw.mib.view.internal.AbstractViewHandler) handler);
            check(page != null && page.extEntry() != null && page.rowSlots() == 6 && page.choiceSlots() == 6
                && readLog().indexOf("ext consent no room for api 2, api 1 limits: java.lang.LinkageError") >= 0,
                "api 2 without room: extension kept on api 1 limits (logged), six slots");
            HostRuntime.call(handler, "activate");
            showView(t);
            page.action(SettingsPage.ACTION_OPEN);
            check(page.isPageVisible() && page.rowVisible(3) && "Off".equals(page.rowValue(1)), "api 2 without room: our page works");
            page.action(SettingsPage.ACTION_BACK);
            page.action(SettingsPage.ACTION_EXT_OPEN);
            check(com.wlcp.hmi.ConsentListEntry.rows[5] != null && com.wlcp.hmi.ConsentListEntry.rows[6] == null
                && page.rowVisible(5) && !page.rowVisible(6), "api 2 without room: six rows, addRow null beyond");
            page.action(SettingsPage.ACTION_BACK);
            HostRuntime.setLifeCycle(handler, 3);
            HostRuntime.call(handler, "deinit");
            factoryState(t, "api 2 without room: after deinit");
        } finally {
            SettingsPage.failGrowForTest = false;
            MenuHook.resetForTest();
        }
    }

    /** The scroll bar is optional: a view without one still gets the page, only without the indicator. */
    static void noScrollbarDonor() throws Exception {
        hookEnv("nobar");
        Tree t = tree("SMI_SETUP_MAIN", 1280, 640, true, false);
        Object handler = HostRuntime.createdHandler(t.view);
        start(handler);
        SettingsPage page = MenuHook.pageOf((de.vw.mib.view.internal.AbstractViewHandler) handler);
        check(page != null && page.scrollbar() == null, "no factory scroll bar: page without the indicator");
        HostRuntime.call(handler, "activate");
        page.action(SettingsPage.ACTION_OPEN);
        check(page.isPageVisible() && page.rowVisible(3), "no factory scroll bar: page works");
        page.action(SettingsPage.ACTION_BACK);
        HostRuntime.setLifeCycle(handler, 3);
        HostRuntime.call(handler, "deinit");
        factoryState(t, "no scroll bar: after deinit");
        MenuHook.resetForTest();
    }

    static void check(boolean ok, String what) {
        checks++;
        if (!ok) {
            throw new IllegalStateException("FAIL " + what);
        }
    }

    // ---------------------------------------------------------------- speed limit file

    static Path unit(String name) throws Exception {
        Path root = tmp.resolve(name);
        Files.createDirectories(root.resolve("mnt/persist/pmcp"));
        Files.createDirectories(root.resolve("mnt/app/carplaymaps"));
        Files.createDirectories(root.resolve("ramdisk"));
        return root;
    }

    static void javaSet(Path root, String set, String use, boolean confirmed) throws Exception {
        Files.write(root.resolve("mnt/app/carplaymaps/HMI_BOOT"),
                (set + " pmcp-guidance3.jar pmcp-sl2.jar\n").getBytes(StandardCharsets.US_ASCII));
        Files.write(root.resolve("mnt/persist/pmcp/last-boot"),
                ("set=" + set + " use=" + use + "\n").getBytes(StandardCharsets.US_ASCII));
        Path ok = root.resolve("mnt/persist/pmcp/ok." + set);
        if (confirmed) Files.write(ok, new byte[0]); else Files.deleteIfExists(ok);
    }

    static Path mode(Path root) {
        return root.resolve("mnt/persist/pmcp/native-speedlimit-mode");
    }

    static String bytes(Path p) throws Exception {
        return Files.exists(p) ? new String(Files.readAllBytes(p), StandardCharsets.ISO_8859_1) : null;
    }

    static String error(SpeedLimitSetting s, int choice) {
        try {
            s.select(choice);
            return null;
        } catch (Exception e) {
            return e.getMessage();
        }
    }

    static void speedLimitFile() throws Exception {
        Path root = unit("file");
        SpeedLimitSetting s = new SpeedLimitSetting(root.toString());
        check(s.count() == 3 && s.choice(0).equals("Off"), "three choices");
        check(s.current() == 0, "no file = off");
        check(error(s, 0) == null && !Files.exists(mode(root)), "off without a file creates nothing (as pmcp.sh)");
        String set = "nai-dbd031ec+rg-7b187484+sl-37b5d948";
        javaSet(root, set, "yes", true);
        check(error(s, 1) == null, "turnto saved");
        check("turnto\n".equals(bytes(mode(root))), "turnto bytes = pmcp.sh echo");
        check(s.current() == 1, "turnto read back");
        check(error(s, 2) == null && "street\n".equals(bytes(mode(root))) && s.current() == 2, "street bytes");
        check(error(s, 0) == null && "off\n".equals(bytes(mode(root))) && s.current() == 0, "off bytes over a file");
        check(!Files.exists(root.resolve("mnt/persist/pmcp/native-speedlimit-mode.pmcp-new")), "no staged file left");
        check(!Files.exists(root.resolve("ramdisk/pmcp-speedlimit.lock")), "lock released");
        String[][] invalid = {{"turnto", "-1"}, {"off\n\n", "-1"}, {"foo\n", "-1"}, {"TURNTO\n", "-1"}, {"", "-1"},
            {"street\n", "2"}};
        for (String[] c : invalid) {
            Files.write(mode(root), c[0].getBytes(StandardCharsets.ISO_8859_1));
            check(s.current() == Integer.parseInt(c[1]), "current() of '" + c[0].replace("\n", "\\n") + "'");
        }
        Files.write(mode(root), "turnto\n".getBytes(StandardCharsets.ISO_8859_1));
        // GEM holds the lock: nothing written, and the lock (not ours) stays
        Files.createDirectories(root.resolve("ramdisk/pmcp-speedlimit.lock"));
        String busy = error(s, 2);
        check(busy != null && busy.startsWith("Busy"), "busy lock refused: " + busy);
        check(error(s, 0) != null, "off also waits for the lock");
        check("turnto\n".equals(bytes(mode(root))), "file unchanged while locked");
        check(Files.isDirectory(root.resolve("ramdisk/pmcp-speedlimit.lock")), "foreign lock left in place");
        Files.delete(root.resolve("ramdisk/pmcp-speedlimit.lock"));
        // no /ramdisk: the lock cannot be taken, as pmcp.sh SPEEDLIMIT_LOCK_BUSY_OR_RAMDISK_UNAVAILABLE
        Files.delete(root.resolve("ramdisk"));
        check(error(s, 2) != null && "turnto\n".equals(bytes(mode(root))), "no ramdisk: nothing written");
        Files.createDirectories(root.resolve("ramdisk"));
        // mode path is a directory
        Files.delete(mode(root));
        Files.createDirectories(mode(root));
        check(error(s, 2) != null && Files.isDirectory(mode(root)), "directory at the mode path refused");
        check(s.current() == -1, "directory reads as invalid");
        Files.delete(mode(root));
    }

    static void speedLimitRules() throws Exception {
        Path root = unit("rules");
        SpeedLimitSetting s = new SpeedLimitSetting(root.toString());
        check(s.blocked(0) == null, "off always allowed");
        check(s.blocked(1) != null && s.blocked(2) != null, "no Java set: blocked");
        javaSet(root, "rg-7b187484", "yes", true);
        check(s.blocked(2).indexOf("sl") >= 0, "without sl: " + s.blocked(2));
        javaSet(root, "sl-37b5d948", "yes", true);
        check(s.blocked(2) == null, "street with sl only");
        check(s.blocked(1).indexOf("rg") >= 0, "turnto needs rg: " + s.blocked(1));
        check(error(s, 1) != null && !Files.exists(mode(root)), "turnto without rg not written");
        javaSet(root, "rg-aa-4f9215bf+sl-37b5d948", "yes", true);
        check(s.blocked(1) != null, "rg-aa is not rg (pmcp.sh current_set)");
        javaSet(root, "rg-7b187484+sl-37b5d948+ui-12345678", "trial", true);
        check(s.blocked(1) == null && s.blocked(2) == null, "confirmed set in its trial boot");
        javaSet(root, "rg-7b187484+sl-37b5d948", "yes", false);
        check(s.blocked(2).indexOf("Save") >= 0, "unconfirmed set: " + s.blocked(2));
        javaSet(root, "rg-7b187484+sl-37b5d948", "no", true);
        check(s.blocked(2).indexOf("restart") >= 0, "set not running this boot: " + s.blocked(2));
        javaSet(root, "rg-7b187484+sl-37b5d948", "yes", true);
        Files.write(root.resolve("mnt/app/carplaymaps/HMI_BOOT"),
                "rg-7b187484+sl-11111111 a.jar b.jar\n".getBytes(StandardCharsets.US_ASCII));
        check(s.blocked(2) != null, "HMI_BOOT changed after boot: last-boot differs");
        javaSet(root, "rg-7b187484+sl-37b5d948", "yes", true);
        Files.write(root.resolve("mnt/persist/pmcp/DISABLED"), new byte[0]);
        check(s.blocked(2).indexOf("rescue") >= 0, "rescue card switch");
        Files.delete(root.resolve("mnt/persist/pmcp/DISABLED"));
        check(s.blocked(1) == null && s.hint().startsWith("Applies"), "all allowed, hint");
        check(SpeedLimitSetting.hasPackage("nai-1+np-2+rg-3+zoom-4+dn-5+sl-6", "sl"), "set parse last");
        check(!SpeedLimitSetting.hasPackage("slx-6", "sl") && !SpeedLimitSetting.hasPackage("sl", "rg"), "set parse");
    }

    // ---------------------------------------------------------------- the page

    static final class Tree {
        View view;
        WidgetList list;
        WidgetCloneFactory factory;
        WidgetCloneable factoryCloned;   // last source the factory clone factory was asked for
        Scrollbar scrollbar;             // the factory scroll bar of the setup list (null: none in this tree)
        WidgetModel[] viewChildren;
        WidgetModel[] listChildren;
    }

    static TextArea text(String name, int id) {
        TextArea t = new TextArea();
        t.set_name(name);
        t.set_targetId(id);
        return t;
    }

    static CommonImage image(String name, int id, int w, int h) {
        CommonImage i = new CommonImage();
        i.set_name(name);
        i.set_targetId(id);
        i.set_width(w);
        i.set_height(h);
        return i;
    }

    static Tree tree(String viewName, int width, int height, boolean withSelector) {
        return tree(viewName, width, height, withSelector, true);
    }

    static Tree tree(String viewName, int width, int height, boolean withSelector, boolean withScrollbar) {
        Tree t = new Tree();
        View view = new View();
        view.set_name(viewName);
        view.set_targetId(1);
        view.set_width(width);
        view.set_height(height);
        Container headline = new Container();
        headline.set_name("headline");
        headline.set_targetId(SettingsPage.ID_HEADLINE);
        Button back = new Button();
        back.set_name("BackButton");
        headline.setChildren(new WidgetModel[] {text("TextLabel", 501), back});

        WidgetList list = new WidgetList();
        list.set_name("WidgetList");
        list.set_targetId(SettingsPage.ID_SETUP_LIST);
        list.set_height(549);
        t.factory = new WidgetCloneFactory() {
            public WidgetCloneable createWidgetCloneable(WidgetCloneable source) {
                t.factoryCloned = source;
                return null;
            }

            public void destroyWidgetCloneable(WidgetCloneable clone) {
            }
        };
        list.setWidgetCloneFactory(t.factory);

        ListItem plainItem = new ListItem();
        plainItem.set_name("SelectDevice");
        Button plain = new Button();
        plain.set_name("Button");
        plain.set_targetId(SettingsPage.ID_PLAIN_ENTRY);
        plain.setChildren(new WidgetModel[] {image("ScaleImage", 502, 1139, 80), text("TextLabel", 101603979)});
        plainItem.setChildren(new WidgetModel[] {plain});

        WidgetList options = new WidgetList();
        options.set_name("DropDownList");
        ListItem optionItem = new ListItem();
        Button option = new Button();
        option.setChildren(new WidgetModel[] {text("RowLabel", 503)});
        optionItem.setChildren(new WidgetModel[] {option});
        options.setChildren(new WidgetModel[] {optionItem});
        DropDown dropDown = new DropDown();
        dropDown.set_name("DropDown");
        dropDown.set_dropDownListRef(options);
        // on the unit the skin supplies these (cloneTree copies them); fewer than 5 skips the arrow adjustment
        dropDown.set_compositeBackgroundImages(new de.vw.mib.graphics.image.Image[0]);
        dropDown.setChildren(new WidgetModel[] {options});
        InactiveArea touch = new InactiveArea();
        touch.set_name("InactiveArea");

        ListItem selectorItem = new ListItem();
        DropDownButton selector = new DropDownButton();
        selector.set_name("DropDownButton");
        selector.set_targetId(withSelector ? SettingsPage.ID_SELECTOR : 999);
        Container arrow = new Container();
        arrow.set_name("ArrowGlowContainer");
        selector.setChildren(new WidgetModel[] {image("ScaleImage", 504, 1139, 80), text("TextLabel", 505),
            text("CurrentConnectiontype", 506), arrow, image("Separator", 507, 2, 80)});
        selector.set_dropDownRef(dropDown);
        selector.set_inactiveAreaRef(touch);
        selectorItem.setChildren(new WidgetModel[] {selector});
        list.setChildren(new WidgetModel[] {plainItem, selectorItem});

        Container popup = new Container();
        popup.set_name("MirrorlinkNotificationPopup");
        popup.setChildren(new WidgetModel[] {image("ScaleImage", SettingsPage.ID_GREY_BAR, 1139, 80)});
        WidgetModel[] children = {image("BackgroundImage", SettingsPage.ID_BACKGROUND, 1280, 640), headline,
            image("Frame", SettingsPage.ID_FRAME, 1280, 16), list, dropDown, touch, popup};
        if (withScrollbar) {
            // as in Ssm_5458: a factory Scrollbar bound to the setup list (Adjustable), at the right edge
            Scrollbar bar = new Scrollbar();
            bar.set_name("Scrollbar");
            bar.set_targetId(508);
            bar.set_x(1240);
            bar.set_y(84);
            bar.set_width(20);
            bar.set_height(549);
            bar.setChildren(new WidgetModel[] {image("ScrollbarImage", 509, 20, 80)});
            bar.set_adjustableWidgetRef(list);
            children = Arrays.copyOf(children, children.length + 1);
            children[children.length - 1] = bar;
            t.scrollbar = bar;
        }
        view.setChildren(children);
        t.view = view;
        t.list = list;
        t.viewChildren = view.getChildren();
        t.listChildren = list.getChildren();
        return t;
    }

    static void hookEnv(String name) throws Exception {
        MenuHook.resetForTest();
        Path root = unit(name);
        MenuHook.root = root.toString();
        MenuHook.offSwitch = root.resolve("pmcp-ui-off").toString();
        javaSet(root, "rg-7b187484+sl-37b5d948+ui-12345678", "trial", true);
    }

    /** As the factory: setup() then init(false); lifecycle CREATED -> INITIALIZED. */
    static void start(Object handler) throws Exception {
        HostRuntime.call(handler, "setup");
        HostRuntime.init(handler);
    }

    static void factoryState(Tree t, String what) {
        check(t.view.getChildren() == t.viewChildren || Arrays.equals(t.view.getChildren(), t.viewChildren),
                what + ": view children are the factory ones");
        check(Arrays.equals(t.list.getChildren(), t.listChildren), what + ": list children are the factory ones");
        check(((TemplateListModel) t.list).getWidgetCloneFactory() == t.factory, what + ": factory clone factory");
    }

    static void pageLifecycle() throws Exception {
        hookEnv("page");
        Tree t = tree("SMI_SETUP_MAIN", 1280, 640, true);
        Object handler = HostRuntime.createdHandler(t.view);
        start(handler);
        check(MenuHook.attachedCount() == 1, "attached at the start of init(), before View.init");
        SettingsPage page = MenuHook.pageOf((de.vw.mib.view.internal.AbstractViewHandler) handler);
        WidgetModel[] vc = t.view.getChildren();
        check(vc.length == t.viewChildren.length + 2, "view gets page and popup");
        for (int i = 0; i < t.viewChildren.length; i++) check(vc[i] == t.viewChildren[i], "factory view child kept " + i);
        WidgetModel[] lc = t.list.getChildren();
        check(lc.length == 3 && lc[0] == t.listChildren[0] && lc[1] == t.listChildren[1], "factory entries kept");
        check(lc[2] == page.entry(), "our entry appended last");
        check(((TemplateListModel) t.list).getWidgetCloneFactory() != t.factory, "entry clone factory installed");
        check(SettingsPage.findId(t.view, SettingsPage.ID_SELECTOR).getParent() == t.listChildren[1], "selector untouched");

        check(page.isAttached(), "factory View.init ran over our widgets");
        // the setup list clones our entry while scrolling: the clone gets a listener, which goes with the clone
        int listenersBefore = page.listenerCount();
        WidgetCloneFactory cf = ((TemplateListModel) t.list).getWidgetCloneFactory();
        WidgetCloneable clone = cf.createWidgetCloneable((WidgetCloneable) page.entry());
        check(clone != null && clone != page.entry() && page.listenerCount() == listenersBefore + 1, "entry clone with listener");
        cf.destroyWidgetCloneable(clone);
        check(page.listenerCount() == listenersBefore, "destroyed clone drops its listener");
        HostRuntime.call(handler, "activate");
        check(!page.isPageVisible() && !page.isPopupVisible(), "activate: factory list shown");
        check("Before street name".equals(page.rowValue(1)) || "Off".equals(page.rowValue(1)), "row value " + page.rowValue(1));
        check("Off".equals(page.rowValue(1)), "no file shows Off");

        page.action(SettingsPage.ACTION_OPEN);
        check(page.isPageVisible() && page.noteText().startsWith("Applies"), "page open, hint: " + page.noteText());
        check(page.rowSlots() == 6 && page.rowVisible(5) && page.rowList().get_itemCount() == 6
            && page.rowList().get_height() == SettingsPage.SCROLL_HEIGHT && page.rowList().getMaximum() > 0 && page.noteVisible(),
            "six rows: six slots, the rows scroll so the note stays under them");
        check(page.scrollbar() != null && page.scrollbar().getParent().is_visible(), "six rows: scroll bar shown");
        check("AID map scale (Android Auto)".equals(page.rowName(5)) && "100% (default)".equals(page.rowValue(5)),
            "row 6: AID map scale Android Auto, default 100%");
        for (int i = 0; i < 6; i++) {
            check(!"AID map scale (CarPlay)".equals(page.rowName(i)), "no CarPlay scale row (the iPhone ignores it): row " + (i + 1));
        }
        check("Current road".equals(page.rowValue(3)), "row 4: road name, default Current road");
        check("Remaining time".equals(page.rowValue(4)), "row 5: time on AID, default Remaining time");
        page.action(SettingsPage.ACTION_ROW + 1);
        check(page.isPopupVisible(), "row opens the choices");
        page.action(SettingsPage.ACTION_CHOICE + 1);
        check(!page.isPopupVisible(), "choice closes the popup");
        Path root = Path.of(MenuHook.root);
        check("turnto\n".equals(bytes(mode(root))), "turnto saved from the page");
        check("Before street name".equals(page.rowValue(1)), "row shows the new value");
        check(page.noteText().startsWith("Saved"), "note after save: " + page.noteText());
        // blocked choice: rg missing
        javaSet(root, "sl-37b5d948+ui-12345678", "trial", true);
        page.action(SettingsPage.ACTION_ROW + 1);
        page.action(SettingsPage.ACTION_CHOICE + 1);
        check(!page.isPopupVisible() && page.noteText().indexOf("rg") >= 0, "blocked choice: reason " + page.noteText());
        page.action(SettingsPage.ACTION_ROW + 1);
        page.action(SettingsPage.ACTION_CHOICE + 2);
        check("street\n".equals(bytes(mode(root))), "street saved");
        // a choice index beyond the setting, a stray code and dismiss do nothing
        page.action(SettingsPage.ACTION_ROW + 1);
        page.action(SettingsPage.ACTION_CHOICE + 5);
        check(page.isPopupVisible() && "street\n".equals(bytes(mode(root))), "unused option slot ignored");
        page.action(SettingsPage.ACTION_DISMISS);
        check(!page.isPopupVisible(), "dismiss");
        page.action(12345);
        page.action(SettingsPage.ACTION_BACK);
        check(!page.isPageVisible(), "back closes the page");
        // a broken setting must not escape action()
        Files.createDirectories(root.resolve("ramdisk/pmcp-speedlimit.lock"));
        page.action(SettingsPage.ACTION_OPEN);
        page.action(SettingsPage.ACTION_ROW + 1);
        page.action(SettingsPage.ACTION_CHOICE);
        check(page.noteText().startsWith("Busy") && "street\n".equals(bytes(mode(root))), "busy shown, nothing written");
        Files.delete(root.resolve("ramdisk/pmcp-speedlimit.lock"));
        // second activation starts from the factory list again
        HostRuntime.setLifeCycle(handler, 3);
        HostRuntime.call(handler, "activate");
        check(!page.isPageVisible(), "re-activate hides the page");

        HostRuntime.setLifeCycle(handler, 3);
        HostRuntime.call(handler, "deinit");
        check(MenuHook.attachedCount() == 0 && !page.isAttached(), "deinit detaches");
        factoryState(t, "after deinit");
        check(t.view.getChildren() == t.viewChildren, "exact factory view array back");
        // the factory may run deinit -> init again without a new setup (screen-area zoom paths): the page comes back
        HostRuntime.setLifeCycle(handler, 2);
        HostRuntime.init(handler);
        check(MenuHook.attachedCount() == 1, "deinit -> init without setup: attached again");
        HostRuntime.call(handler, "activate");
        HostRuntime.call(handler, "deactivate");
        HostRuntime.call(handler, "deinit");
        factoryState(t, "after the second deinit");
        HostRuntime.setLifeCycle(handler, 1);
        HostRuntime.call(handler, "destroy");
        factoryState(t, "after destroy");
        // setup again (view reused after teardown): a fresh page
        HostRuntime.setLifeCycle(handler, 1);
        start(handler);
        check(MenuHook.attachedCount() == 1, "attached again after a new setup");
        HostRuntime.setLifeCycle(handler, 3);
        HostRuntime.call(handler, "deinit");
        factoryState(t, "after second deinit");
        check(readLog().indexOf("PAGE_DETACHED failures=0") >= 0, "clean detach logged");
    }

    static void missingDonorKeepsFactory() throws Exception {
        hookEnv("missing");
        Tree t = tree("SMI_SETUP_MAIN", 1280, 640, false);
        Object handler = HostRuntime.createdHandler(t.view);
        start(handler);
        check(MenuHook.attachedCount() == 0, "no attach without the selector donor");
        factoryState(t, "missing donor");
        check(t.view.getChildren() == t.viewChildren, "view array not even replaced");
        check(readLog().indexOf("Missing stock template 40267630") >= 0, "reason logged");
        HostRuntime.setLifeCycle(handler, 3);
        HostRuntime.call(handler, "activate");
        HostRuntime.setLifeCycle(handler, 3);
        HostRuntime.call(handler, "deinit");
        factoryState(t, "missing donor after lifecycle");

        hookEnv("canvas");
        Tree small = tree("SMI_SETUP_MAIN", 800, 480, true);
        handler = HostRuntime.createdHandler(small.view);
        start(handler);
        check(MenuHook.attachedCount() == 0, "800x480 canvas refused");
        factoryState(small, "800x480");
    }

    static void otherViewsUntouched() throws Exception {
        hookEnv("other");
        Tree t = tree("SYSTEM_SETUP_UNITS", 1280, 640, true);
        Object handler = HostRuntime.createdHandler(t.view);
        start(handler);
        check(MenuHook.attachedCount() == 0, "other view not attached");
        factoryState(t, "other view");
        HostRuntime.setLifeCycle(handler, 3);
        HostRuntime.call(handler, "activate");
        HostRuntime.fatal(handler, new IllegalStateException("not ours"));
        check(!new File(MenuHook.offSwitch).exists(), "failure of another view does not switch us off");
    }

    static void offSwitchAndFailure() throws Exception {
        hookEnv("off");
        Files.write(Path.of(MenuHook.offSwitch), new byte[0]);
        Tree t = tree("SMI_SETUP_MAIN", 1280, 640, true);
        Object handler = HostRuntime.createdHandler(t.view);
        start(handler);
        check(MenuHook.attachedCount() == 0, "off switch keeps the view factory");
        factoryState(t, "off switch");

        hookEnv("failure");
        Tree a = tree("SMI_SETUP_MAIN", 1280, 640, true);
        Object h1 = HostRuntime.createdHandler(a.view);
        start(h1);
        check(MenuHook.attachedCount() == 1, "attached before the failure");
        HostRuntime.call(h1, "activate");
        SettingsPage p1 = MenuHook.pageOf((de.vw.mib.view.internal.AbstractViewHandler) h1);
        // an entry clone alive (the list scrolled), then a lifecycle error: the factory fatalError only logs and goes on
        WidgetCloneFactory cf = ((TemplateListModel) a.list).getWidgetCloneFactory();
        int listeners = p1.listenerCount();
        WidgetCloneable alive = cf.createWidgetCloneable((WidgetCloneable) p1.entry());
        check(p1.listenerCount() == listeners + 1, "entry clone alive before the failure");
        HostRuntime.fatal(h1, new IllegalStateException("lifecycle error in our view"));
        check(new File(MenuHook.offSwitch).exists(), "failure sets the off switch");
        check(MenuHook.attachedCount() == 1 && p1.isAttached(), "failure leaves the page in the tree until deinit");
        check(((TemplateListModel) a.list).getWidgetCloneFactory() == cf, "our clone factory stays for the factory teardown");
        check(readLog().indexOf("lifecycle error in our view") >= 0, "stack logged");
        // the factory teardown destroys the clone through the list's clone factory: still ours, no NPE on clone data
        cf.destroyWidgetCloneable(alive);
        check(p1.listenerCount() == listeners, "clone destroyed by our factory after the failure");
        HostRuntime.setLifeCycle(h1, 3);
        HostRuntime.call(h1, "deinit");
        check(MenuHook.attachedCount() == 0 && !p1.isAttached(), "end-of-deinit hook detaches after the failure");
        factoryState(a, "detached after failure");
        check(readLog().lastIndexOf("PAGE_DETACHED failures=0") > readLog().indexOf("lifecycle error in our view"),
                "clean detach after the failure");
        HostRuntime.setLifeCycle(h1, 1);
        HostRuntime.call(h1, "destroy");
        factoryState(a, "after destroy");
        Tree b = tree("SMI_SETUP_MAIN", 1280, 640, true);
        Object h2 = HostRuntime.createdHandler(b.view);
        start(h2);
        check(MenuHook.attachedCount() == 0, "no new page after a failure");
        factoryState(b, "after failure");
        MenuHook.resetForTest();

        // our entry clone fails (any Throwable): the list gets a factory clone of the factory entry, nothing thrown
        hookEnv("clonefail");
        Tree c = tree("SMI_SETUP_MAIN", 1280, 640, true);
        Object h3 = HostRuntime.createdHandler(c.view);
        start(h3);
        SettingsPage p3 = MenuHook.pageOf((de.vw.mib.view.internal.AbstractViewHandler) h3);
        WidgetCloneFactory cf3 = ((TemplateListModel) c.list).getWidgetCloneFactory();
        int before = p3.listenerCount();
        SettingsPage.failCloneForTest = true;
        WidgetCloneable fallback;
        try {
            fallback = cf3.createWidgetCloneable((WidgetCloneable) p3.entry());
        } finally {
            SettingsPage.failCloneForTest = false;
        }
        check(c.factoryCloned != null && c.factoryCloned != p3.entry() && Arrays.asList(c.listChildren).contains(c.factoryCloned)
                && p3.listenerCount() == before, "clone failure: the factory clones the factory entry instead");
        check(new File(MenuHook.offSwitch).exists() && readLog().indexOf("ENTRY_CLONE_FAILED") >= 0, "clone failure: off switch, logged");
        cf3.destroyWidgetCloneable(fallback);
        HostRuntime.setLifeCycle(h3, 3);
        HostRuntime.call(h3, "deinit");
        factoryState(c, "after a clone failure");
        Tree d = tree("SMI_SETUP_MAIN", 1280, 640, true);
        start(HostRuntime.createdHandler(d.view));
        check(MenuHook.attachedCount() == 0, "no page after a clone failure");
        MenuHook.resetForTest();
    }

    // ---------------------------------------------------------------- Changes: Save (= GEM 5. Confirm)

    static void trialSave() throws Exception {
        Path root = unit("trial");
        Path p = root.resolve("mnt/persist/pmcp");
        TrialSetting t = new TrialSetting(root.toString());
        check(t.blocked(0) != null && "Saved".equals(t.valueText()) && t.hint() == null, "nothing installed: nothing to save");
        // Java set in its trial start (lsd.sh: trial marker + last-boot use=trial)
        javaSet(root, "rg-7b187484+ui-12345678", "trial", false);
        Files.write(p.resolve("trial.rg-7b187484+ui-12345678"), new byte[0]);
        check(t.blocked(0) == null && t.valueText().startsWith("Not saved") && t.hint() != null, "trial start: save offered");
        SpeedLimitSetting sl = new SpeedLimitSetting(root.toString());
        javaSet(root, "rg-7b187484+sl-37b5d948+ui-12345678", "trial", false);
        Files.write(p.resolve("trial.rg-7b187484+sl-37b5d948+ui-12345678"), new byte[0]);
        check(sl.blocked(1).indexOf("Changes") >= 0, "speed limit points at Changes: " + sl.blocked(1));
        check(t.select(0).startsWith("Saved") && Files.exists(p.resolve("ok.rg-7b187484+sl-37b5d948+ui-12345678")), "save writes ok.SET");
        check(bytes(p.resolve("boot.log")).indexOf("page-ok set=rg-7b187484+sl-37b5d948+ui-12345678") >= 0, "boot.log records the page save");
        check(sl.blocked(1) == null, "speed limit allowed after the save");
        check(t.blocked(0) != null && "Saved".equals(t.valueText()), "saved: nothing more to save");
        check(error(t) != null, "second save refused");
        // a factory start after a failed trial (use=no) can never be saved
        javaSet(root, "nai-11111111+ui-12345678", "no", false);
        Files.write(p.resolve("trial.nai-11111111+ui-12345678"), new byte[0]);
        check(t.blocked(0) != null, "use=no: no save");
        // the trial marker without this start's last-boot (set changed after the boot): no save
        javaSet(root, "nai-11111111+ui-12345678", "trial", false);
        Files.write(root.resolve("mnt/app/carplaymaps/HMI_BOOT"), "nai-22222222+ui-12345678 x.jar\n".getBytes(StandardCharsets.US_ASCII));
        check(t.blocked(0) != null, "HMI_BOOT changed after the boot: no save");
        // rescue card: never saved from the page
        javaSet(root, "nai-11111111+ui-12345678", "trial", false);
        Files.write(p.resolve("DISABLED"), new byte[0]);
        check(t.blocked(0).indexOf("rescue") >= 0 && "Off (rescue card)".equals(t.valueText()), "rescue card: no save");
        Files.delete(p.resolve("DISABLED"));
        // Android Auto trial (persist marker + this start's RAM marker), Java already saved
        Files.write(p.resolve("ok.nai-11111111+ui-12345678"), new byte[0]);
        Files.createDirectories(root.resolve("mnt/app/carplaymaps/aa"));
        Files.write(root.resolve("mnt/app/carplaymaps/aa/AA_BOOT"), "gamma-aaaaaaaa-bbbbbbbb-cccccccc\n".getBytes(StandardCharsets.US_ASCII));
        Files.write(p.resolve("aa-trial.gamma-aaaaaaaa-bbbbbbbb-cccccccc"), new byte[0]);
        Files.write(p.resolve("aa-ok.gamma-old"), new byte[0]);
        check(t.blocked(0) != null, "AA trial used in an earlier start (no RAM marker): no save");
        Files.write(root.resolve("ramdisk/pmcp-aa-trial.gamma-aaaaaaaa-bbbbbbbb-cccccccc"), new byte[0]);
        check(t.blocked(0) == null, "AA trial start: save offered");
        t.select(0);
        check(Files.exists(p.resolve("aa-ok.gamma-aaaaaaaa-bbbbbbbb-cccccccc")) && !Files.exists(p.resolve("aa-ok.gamma-old")),
                "AA save: aa-ok of this set only");
        // AA installed, phone not connected yet: no AA trial, the row does not claim "Saved"
        Path q = root.resolve("mnt/persist/pmcp");
        Files.write(root.resolve("mnt/app/carplaymaps/aa/AA_BOOT"), "gamma-dddddddd-eeeeeeee-ffffffff\n".getBytes(StandardCharsets.US_ASCII));
        check(t.valueText().startsWith("Android Auto: connect") && t.blocked(0).indexOf("phone") >= 0, "AA waiting for the phone: " + t.valueText());
        Files.write(q.resolve("aa-trial.gamma-dddddddd-eeeeeeee-ffffffff"), new byte[0]);
        check("Android Auto not saved".equals(t.valueText()), "AA trial used in an earlier start: not saved");
        // both trials in one start: one Save confirms both
        javaSet(root, "np-33333333+ui-12345678", "trial", false);
        Files.write(q.resolve("trial.np-33333333+ui-12345678"), new byte[0]);
        Files.write(root.resolve("ramdisk/pmcp-aa-trial.gamma-dddddddd-eeeeeeee-ffffffff"), new byte[0]);
        t.select(0);
        check(Files.exists(q.resolve("ok.np-33333333+ui-12345678")) && Files.exists(q.resolve("aa-ok.gamma-dddddddd-eeeeeeee-ffffffff"))
                && "Saved".equals(t.valueText()), "both trials saved at once");
        // CarPlay-only save leaves the AA confirmation alone
        javaSet(root, "zoom-44444444+ui-12345678", "trial", false);
        Files.write(q.resolve("trial.zoom-44444444+ui-12345678"), new byte[0]);
        t.select(0);
        check(Files.exists(q.resolve("aa-ok.gamma-dddddddd-eeeeeeee-ffffffff")), "CarPlay-only save keeps aa-ok");
        // a set id that is not a plain name is never used as a file name
        Files.write(root.resolve("mnt/app/carplaymaps/HMI_BOOT"), "../x x.jar\n".getBytes(StandardCharsets.US_ASCII));
        check(t.javaPending() == null, "path-like set id ignored");
    }

    // ---------------------------------------------------------------- CarPlay map on AID (AID_MAP_OFF)

    static void aidMap() throws Exception {
        Path root = unit("aidmap");
        Path flag = root.resolve("mnt/persist/pmcp/AID_MAP_OFF");
        AidMapSetting a = new AidMapSetting(root.toString());
        check(a.current() == 0 && "On".equals(a.valueText()), "no flag: On");
        check(a.blocked(1) != null && error(a) != null, "no pmcp supervisor: blocked");
        Path aaDir = root.resolve("mnt/app/carplaymaps/aa");
        Files.createDirectories(aaDir);
        Files.write(aaDir.resolve("AA_BOOT"), "gamma-8cf95553-a6e484fe-716516eb\n".getBytes(StandardCharsets.US_ASCII));
        check(a.blocked(1) != null, "AA set with an older feeder: blocked");
        Files.write(aaDir.resolve("AA_BOOT"), "gamma-8cf95553-2b28911f-716516eb\n".getBytes(StandardCharsets.US_ASCII));
        check(a.aaReads() && a.blocked(1) == null, "AA set with feeder v23 (2b28911f): free without the supervisor");
        Files.write(aaDir.resolve("AA_BOOT"), "most-8cf95553-2b28911f-716516eb\n".getBytes(StandardCharsets.US_ASCII));
        check(!a.aaReads(), "not a gamma set: AA does not count");
        Files.delete(aaDir.resolve("AA_BOOT"));
        Files.createDirectories(root.resolve("ramdisk/pmcp-most"));
        Files.write(root.resolve("ramdisk/pmcp-most/sup.pid"), "123\n".getBytes(StandardCharsets.US_ASCII));
        check(a.blocked(1) == null, "supervisor running: free");
        check(a.select(1).startsWith("Saved") && Files.isRegularFile(flag) && a.current() == 1, "Off saved: flag file");
        check(a.select(1).startsWith("Saved") && Files.isRegularFile(flag), "Off twice: still one flag");
        check(a.select(0).startsWith("Saved") && !Files.exists(flag) && a.current() == 0, "On saved: flag removed");
        check(a.select(0).startsWith("Saved"), "On twice: fine");
        Path bare = tmp.resolve("aidmap-bare");
        Files.createDirectories(bare.resolve("ramdisk/pmcp-most"));
        Files.write(bare.resolve("ramdisk/pmcp-most/sup.pid"), "1\n".getBytes(StandardCharsets.US_ASCII));
        AidMapSetting b = new AidMapSetting(bare.toString());
        check(b.blocked(1) != null && !Files.exists(bare.resolve("mnt/persist/pmcp")), "no pmcp persist dir: blocked, nothing made");
        check(readLog().contains("AID_MAP_OFF") && readLog().contains("AID_MAP_ON"), "switch logged");
    }

    // ---------------------------------------------------------------- Road name on AID (ROAD_NAME_NEXT, issue #12)

    static void roadName() throws Exception {
        Path root = unit("roadname");
        Path flag = root.resolve("mnt/persist/pmcp/ROAD_NAME_NEXT");
        Path staged = root.resolve("mnt/persist/pmcp/ROAD_NAME_NEXT.pmcp-new");
        Path boot = root.resolve("mnt/app/carplaymaps/HMI_BOOT");
        RoadNameSetting r = new RoadNameSetting(root.toString());
        check("Road name on AID".equals(r.label()) && r.count() == 2 && "Current road".equals(r.choice(0))
                && "Next road".equals(r.choice(1)), "row texts");
        check(r.current() == 0 && "Current road".equals(r.valueText()), "no flag: Current road (default)");
        check(r.blocked(0) == null, "Current road is always allowed while pmcp is installed");
        check(r.blocked(1) != null, "no Java set: Next road blocked");
        Files.write(boot, "np-8b4ce2fa+sl-37b5d948 use=yes\n".getBytes(StandardCharsets.US_ASCII));
        check(r.blocked(1) != null && !Files.exists(flag), "set without rg: blocked, nothing written");
        Files.write(boot, "np-202611291603+rg-202611291603+sl-202611041257 use=yes\n".getBytes(StandardCharsets.US_ASCII));
        check(r.blocked(1) != null && r.blocked(1).indexOf("2.2") >= 0 && error1(r) != null && !Files.exists(flag),
                "rg older than 202612152307 (no flag reader): Next road blocked, nothing written");
        check(r.blocked(0) == null, "old rg: Current road still allowed");
        Files.write(boot, "np-8b4ce2fa+rg-ed550636+sl-37b5d948 use=yes\n".getBytes(StandardCharsets.US_ASCII));
        check(r.blocked(1) != null, "rg with a hash id (old set): blocked");
        check(!RoadNameSetting.rgReads("rg-20261215230") && !RoadNameSetting.rgReads("rg-2026121523O7")
                && !RoadNameSetting.rgReads("rgx-202701010000") && RoadNameSetting.rgReads("nai-202610241919+rg-202612152307")
                && RoadNameSetting.rgReads("rg-202701010000") && !RoadNameSetting.rgReads(""), "rg date parsing");
        Files.write(boot, "np-202611291603+rg-202612152307+sl-202611041257 use=yes\n".getBytes(StandardCharsets.US_ASCII));
        check(r.blocked(1) == null, "set with rg 202612152307: free");
        Files.write(boot, "np-202611291603+rg-202701010000 use=yes\n".getBytes(StandardCharsets.US_ASCII));
        check(r.blocked(1) == null, "set with a newer rg: free");
        Files.write(staged, "junk".getBytes(StandardCharsets.US_ASCII));
        check(r.select(1).startsWith("Saved") && Files.isRegularFile(flag) && r.current() == 1
                && "Next road".equals(r.valueText()), "Next road saved: flag file");
        check("next\n".equals(new String(Files.readAllBytes(flag), StandardCharsets.US_ASCII)) && !Files.exists(staged),
                "flag content read back, old staged file gone");
        check(r.select(1).startsWith("Saved") && Files.isRegularFile(flag) && !Files.exists(staged), "Next twice: one flag");
        check(r.select(0).startsWith("Saved") && !Files.exists(flag) && r.current() == 0, "Current road saved: flag removed");
        check(r.select(0).startsWith("Saved"), "Current twice: fine");
        Files.createDirectories(flag);
        check(r.current() == -1 && "Unknown (current road)".equals(r.valueText()), "flag path is a directory: unknown");
        check(error(r) != null, "directory flag: not saved");
        Files.delete(flag);
        boolean threw = false;
        try {
            r.select(2);
        } catch (IllegalArgumentException expected) {
            threw = true;
        }
        check(threw, "unknown choice rejected");
        Path bare = tmp.resolve("roadname-bare");
        Files.createDirectories(bare.resolve("mnt/app/carplaymaps"));
        Files.write(bare.resolve("mnt/app/carplaymaps/HMI_BOOT"), "rg-202612152307 use=yes\n".getBytes(StandardCharsets.US_ASCII));
        RoadNameSetting b = new RoadNameSetting(bare.toString());
        check(b.blocked(0) != null && b.blocked(1) != null && error(b) != null
                && !Files.exists(bare.resolve("mnt/persist/pmcp")), "no pmcp persist dir: blocked, nothing made");
        check(readLog().contains("ROAD_NAME_NEXT") && readLog().contains("ROAD_NAME_CURRENT"), "switch logged");
    }

    // ---------------------------------------------------------------- Time on AID (AID_TIME_ARRIVAL)

    static void aidTime() throws Exception {
        Path root = unit("aidtime");
        Path flag = root.resolve("mnt/persist/pmcp/AID_TIME_ARRIVAL");
        Path staged = root.resolve("mnt/persist/pmcp/AID_TIME_ARRIVAL.pmcp-new");
        Path boot = root.resolve("mnt/app/carplaymaps/HMI_BOOT");
        AidTimeSetting r = new AidTimeSetting(root.toString());
        check("Time on AID".equals(r.label()) && r.count() == 2 && "Remaining time".equals(r.choice(0))
                && "Arrival time".equals(r.choice(1)), "time: row texts");
        check(r.current() == 0 && "Remaining time".equals(r.valueText()), "time: no flag = Remaining time (default)");
        check(r.blocked(0) == null, "time: Remaining time always allowed while pmcp is installed");
        check(r.blocked(1) != null, "time: no Java set: Arrival time blocked");
        Files.write(boot, "np-8b4ce2fa+sl-37b5d948 use=yes\n".getBytes(StandardCharsets.US_ASCII));
        check(r.blocked(1) != null && !Files.exists(flag), "time: set without rg: blocked, nothing written");
        Files.write(boot, "np-202611291603+rg-202612170017+sl-202611041257 use=yes\n".getBytes(StandardCharsets.US_ASCII));
        check(r.blocked(1) != null && error1(r) != null && !Files.exists(flag),
                "time: rg 202612170017 (2.2.1, no flag reader): Arrival time blocked, nothing written");
        check(r.blocked(0) == null, "time: old rg: Remaining time still allowed");
        Files.write(boot, ("np-202611291603+rg-" + AidTimeSetting.RG_MIN_DATE + "+sl-202611041257 use=yes\n")
                .getBytes(StandardCharsets.US_ASCII));
        check(r.blocked(1) == null, "time: set with the first rg that reads the flag: free");
        Files.write(boot, "np-202611291603+rg-202801010000 use=yes\n".getBytes(StandardCharsets.US_ASCII));
        check(r.blocked(1) == null, "time: newer rg: free");
        Files.write(staged, "junk".getBytes(StandardCharsets.US_ASCII));
        check(r.select(1).startsWith("Saved") && Files.isRegularFile(flag) && r.current() == 1
                && "Arrival time".equals(r.valueText()), "time: Arrival time saved: flag file");
        check("arrival\n".equals(new String(Files.readAllBytes(flag), StandardCharsets.US_ASCII)) && !Files.exists(staged),
                "time: flag content read back, old staged file gone");
        check(r.select(1).startsWith("Saved") && Files.isRegularFile(flag) && !Files.exists(staged), "time: Arrival twice: one flag");
        check(r.select(0).startsWith("Saved") && !Files.exists(flag) && r.current() == 0, "time: Remaining saved: flag removed");
        check(r.select(0).startsWith("Saved"), "time: Remaining twice: fine");
        Files.createDirectories(flag);
        check(r.current() == -1 && "Unknown (remaining time)".equals(r.valueText()), "time: flag path is a directory: unknown");
        check(error(r) != null, "time: directory flag: not saved");
        Files.delete(flag);
        boolean threw = false;
        try {
            r.select(2);
        } catch (IllegalArgumentException expected) {
            threw = true;
        }
        check(threw, "time: unknown choice rejected");
        check(RoadNameSetting.rgReads("rg-202612152307") && RoadNameSetting.rgAtLeast("rg-202612172334", "202612172334")
                && !RoadNameSetting.rgAtLeast("rg-202612172333", "202612172334"), "time: shared rg date check");
        Path bare = tmp.resolve("aidtime-bare");
        Files.createDirectories(bare.resolve("mnt/app/carplaymaps"));
        Files.write(bare.resolve("mnt/app/carplaymaps/HMI_BOOT"), ("rg-" + AidTimeSetting.RG_MIN_DATE + " use=yes\n")
                .getBytes(StandardCharsets.US_ASCII));
        AidTimeSetting b = new AidTimeSetting(bare.toString());
        check(b.blocked(0) != null && b.blocked(1) != null && error(b) != null
                && !Files.exists(bare.resolve("mnt/persist/pmcp")), "time: no pmcp persist dir: blocked, nothing made");
        check(readLog().contains("AID_TIME_ARRIVAL") && readLog().contains("AID_TIME_REMAINING"), "time: switch logged");
    }

    // ---------------------------------------------------------------- AID map scale (AID_SCALE_CP / AID_SCALE_AA)

    static void aidScale() throws Exception {
        Path root = unit("aidscale");
        Path cp = root.resolve("mnt/persist/pmcp/AID_SCALE_CP");
        Path aa = root.resolve("mnt/persist/pmcp/AID_SCALE_AA");
        Path staged = root.resolve("mnt/persist/pmcp/AID_SCALE_CP.pmcp-new");
        AidScaleSetting c = new AidScaleSetting(root.toString(), true);
        AidScaleSetting a = new AidScaleSetting(root.toString(), false);
        check("AID map scale (CarPlay)".equals(c.label()) && "AID map scale (Android Auto)".equals(a.label())
                && c.count() == 3 && a.count() == 3 && "100% (default)".equals(c.choice(0)) && "90%".equals(c.choice(1))
                && "80%".equals(c.choice(2)), "scale: row texts (no 70%)");
        check(c.current() == 0 && a.current() == 0 && "100% (default)".equals(c.valueText()), "scale: no file = 100% (default)");
        check("aid-scale".equals(AidScaleSetting.CP_FEATURE), "scale: wired CarPlay feature name aid-scale");
        check(AidScaleSetting.listed("7e1c0eba", AidScaleSetting.AA_SCALE_HOOKS)
                && !AidScaleSetting.listed("8e44075c", AidScaleSetting.AA_SCALE_HOOKS), "scale: AA hook g4 7e1c0eba reads the scale");
        for (int i = 0; i < 3; i++) {
            check(c.blocked(i) == null && a.blocked(i) == null, "scale: choice " + i + " free while pmcp is installed");
        }
        Files.write(staged, "junk".getBytes(StandardCharsets.US_ASCII));
        String note = c.select(1);
        check(note.startsWith("Saved") && note.indexOf("once supported") >= 0, "scale: no reader: saved, takes effect once supported");
        check("90\n".equals(new String(Files.readAllBytes(cp), StandardCharsets.US_ASCII)) && !Files.exists(staged)
                && !Files.exists(aa) && c.current() == 1 && "90%".equals(c.valueText()), "scale: CP 90 written, AA untouched");
        check(c.select(2).startsWith("Saved") && "80\n".equals(new String(Files.readAllBytes(cp), StandardCharsets.US_ASCII))
                && c.current() == 2, "scale: CP 80 replaces 90");
        check(a.select(2).startsWith("Saved") && "80\n".equals(new String(Files.readAllBytes(aa), StandardCharsets.US_ASCII))
                && a.current() == 2 && c.current() == 2, "scale: AA 80 in its own file");
        check(c.select(0).startsWith("Saved") && "100\n".equals(new String(Files.readAllBytes(cp), StandardCharsets.US_ASCII))
                && c.current() == 0 && "100% (default)".equals(c.valueText()), "scale: 100% writes 100");
        check(c.select(0).startsWith("Saved") && c.current() == 0, "scale: 100% twice: fine");
        Files.write(cp, "100".getBytes(StandardCharsets.US_ASCII));
        check(c.current() == -1 && "Unknown (100%)".equals(c.valueText()), "scale: no newline: unknown (readers: 100)");
        Files.write(cp, "85\n".getBytes(StandardCharsets.US_ASCII));
        check(c.current() == -1, "scale: 85: unknown");
        Files.write(cp, "70\n".getBytes(StandardCharsets.US_ASCII));
        check(c.current() == -1, "scale: 70 (dropped): unknown");
        Files.delete(cp);
        Files.createDirectories(cp);
        check(c.current() == -1 && error1(c) != null, "scale: directory flag: unknown, not saved");
        Files.delete(cp);
        // a reader that is known: the note says when it applies
        Files.write(root.resolve("mnt/app/carplaymaps/PMCP_VERSION"), "x\n".getBytes(StandardCharsets.US_ASCII));
        check(!c.readerPresent(), "scale: unknown CP version: no reader");
        Files.createDirectories(root.resolve("mnt/app/carplaymaps/aa"));
        Files.write(root.resolve("mnt/app/carplaymaps/aa/AA_BOOT"), "gamma-h1-2b28911f-c1\n".getBytes(StandardCharsets.US_ASCII));
        Path boot = root.resolve("mnt/app/carplaymaps/aa/AA_BOOT");
        String aaBoot = boot.toString();
        check("2b28911f".equals(AidMapSetting.feeder(aaBoot)) && "h1".equals(AidMapSetting.hook(aaBoot))
                && !a.readerPresent(), "scale: hook h1 parsed, does not read the scale");
        Files.write(boot, "gamma-2b28911f-7e1c0eba-c1\n".getBytes(StandardCharsets.US_ASCII));
        check(!a.readerPresent(), "scale: 7e1c0eba as the feeder part: no reader (hook part only)");
        Files.write(boot, "gamma-8e44075c-7481fd43-716516eb\n".getBytes(StandardCharsets.US_ASCII));
        check(!a.readerPresent(), "scale: hook 8e44075c (never shipped): no reader");
        Files.write(boot, "gamma-7e1c0eba-7481fd43-716516eb\n".getBytes(StandardCharsets.US_ASCII));
        check("7e1c0eba".equals(AidMapSetting.hook(aaBoot)) && a.readerPresent() && !c.readerPresent(),
                "scale: AA set with hook g4: AA reader present, CarPlay still none");
        check("Saved. Applies from the next phone connection.".equals(a.select(1)) && a.current() == 1,
                "scale: AA with reader: applies from the next connection");
        Files.write(boot, "gamma-7e1c0eba-7481fd43\n".getBytes(StandardCharsets.US_ASCII));
        check(AidMapSetting.hook(aaBoot) == null && !a.readerPresent(), "scale: set id without conf part: no reader");
        Files.write(boot, "beta-7e1c0eba-7481fd43-c1\n".getBytes(StandardCharsets.US_ASCII));
        check(AidMapSetting.hook(aaBoot) == null && !a.readerPresent(), "scale: not a gamma set: no reader");
        // wired: capability "features ... aid-scale ..." in carplaymaps/FEATURES (written by the CP installer)
        Path cf = root.resolve("mnt/app/carplaymaps/FEATURES");
        check(!c.readerPresent(), "scale: no CP FEATURES file: no wired reader");
        String[] noCp = {"feature aid-scale\n", "features aid-scaleX\n", "features\n", "xfeatures aid-scale\n",
            "features|aid-scale\n", "FEATURES aid-scale\n", "# features aid-scale\n", ""};
        for (int k = 0; k < noCp.length; k++) {
            Files.write(cf, noCp[k].getBytes(StandardCharsets.US_ASCII));
            check(!c.readerPresent(), "scale: CP FEATURES '" + noCp[k].trim() + "': no wired reader");
        }
        String[] yesCp = {"features aid-scale\n", "features aid-scale", "features other aid-scale\n",
            "features\taid-scale\r\n", "other line\nfeatures aid-scale\n", "features  aid-scale  next\n"};
        for (int k = 0; k < yesCp.length; k++) {
            Files.write(cf, yesCp[k].getBytes(StandardCharsets.US_ASCII));
            check(c.readerPresent() && AidScaleSetting.cpFeature(cf.toString(), "aid-scale") && !a.readerPresent(),
                    "scale: CP FEATURES '" + yesCp[k].trim() + "': wired reader (AA row unaffected)");
        }
        check(c.select(1).startsWith("Saved. Applies from the next phone connection"), "scale: CP note with the wired reader");
        Files.delete(cf);
        Files.createDirectories(cf);
        check(!c.readerPresent(), "scale: CP FEATURES is a directory: no wired reader");
        Files.delete(cf);
        // wireless: capability "feature|aid-scale" in wlcp/bt/FLAGS (header "FLAGS 1")
        Path wl = root.resolve("mnt/app/wlcp/bt/FLAGS");
        check(!c.readerPresent(), "scale: no WL FLAGS file: no wireless reader");
        Files.createDirectories(wl.getParent());
        Files.write(wl, "FLAGS 2\nfeature|aid-scale\n".getBytes(StandardCharsets.US_ASCII));
        check(!c.readerPresent(), "scale: WL FLAGS with another header: no reader");
        Files.write(wl, "feature|aid-scale\n".getBytes(StandardCharsets.US_ASCII));
        check(!c.readerPresent(), "scale: WL FLAGS without the header: no reader");
        Files.write(wl, "FLAGS 1\nfeature|day-night\nfeature|aid-scaleX\nfeature|aid-scale|x\nxfeature|aid-scale\n".getBytes(StandardCharsets.US_ASCII));
        check(!c.readerPresent(), "scale: WL FLAGS without the line: no reader");
        Files.write(wl, "FLAGS 1\n".getBytes(StandardCharsets.US_ASCII));
        check(!c.readerPresent(), "scale: WL FLAGS header only: no reader");
        Files.write(wl, "FLAGS 1\nfeature|day-night\nfeature|aid-scale\n".getBytes(StandardCharsets.US_ASCII));
        check(c.readerPresent() && AidScaleSetting.wlFeature(wl.toString(), "aid-scale"), "scale: WL feature|aid-scale: wireless reader");
        Files.write(wl, "FLAGS 1\nfeature|aid-scale".getBytes(StandardCharsets.US_ASCII));
        check(c.readerPresent(), "scale: last line without newline: reader");
        check(c.select(1).startsWith("Saved. Applies from the next phone connection (wireless"), "scale: CP note with a reader");
        Files.delete(wl);
        check(AidScaleSetting.listed("v", new String[] {"u", "v"}) && !AidScaleSetting.listed(null, new String[] {"v"}),
                "scale: list match");
        boolean threw = false;
        try {
            c.select(3);
        } catch (IllegalArgumentException expected) {
            threw = true;
        }
        check(threw, "scale: unknown choice rejected");
        Path bare = tmp.resolve("aidscale-bare");
        Files.createDirectories(bare);
        AidScaleSetting b = new AidScaleSetting(bare.toString(), false);
        check(b.blocked(1) != null && error1(b) != null && !Files.exists(bare.resolve("mnt/persist/pmcp")),
                "scale: no pmcp persist dir: blocked, nothing made");
        check(readLog().contains("AID_SCALE_CP 90") && readLog().contains("AID_SCALE_AA 80")
                && readLog().contains("AID_SCALE_CP 100"), "scale: switch logged");
    }

    static String error(Setting s) {
        try {
            s.select(0);
            return null;
        } catch (Exception e) {
            return e.getMessage();
        }
    }

    static String error1(Setting s) {
        try {
            s.select(1);
            return null;
        } catch (Exception e) {
            return e.getMessage();
        }
    }

    static String readLog() throws Exception {
        Path old = Path.of(UiLog.path + ".1");   // rotated at UiLog.MAX_BYTES: the older half first
        return (Files.exists(old) ? bytes(old) : "") + (Files.exists(Path.of(UiLog.path)) ? bytes(Path.of(UiLog.path)) : "");
    }
}
