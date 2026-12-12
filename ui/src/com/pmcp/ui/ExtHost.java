/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui;

import com.pmcp.ui.ext.ChoiceListener;
import com.pmcp.ui.ext.Entry;
import com.pmcp.ui.ext.MenuExtension;
import com.pmcp.ui.ext.MenuHost;
import com.pmcp.ui.ext.Page;
import com.pmcp.ui.ext.Page2;
import com.pmcp.ui.ext.Row;

/**
 * pmcp-ui's side of the extension point (package com.pmcp.ui.ext, API 1 and API 2) for one SettingsPage: the
 * extension's entry in the setup list and its page, drawn with the same cloned rows and popup as our own page. The
 * API the extension asked for sets the limits (rowLimit, choiceLimit); everything else is the same for both. Every call into the
 * extension goes through call(): one Throwable turns the extension off until the next unit start (MenuHook keeps the
 * id), removes its entry and is logged as "ext <id> off: <throwable>".
 *
 * Model only: SettingsPage owns every widget and reads the state below in fill()/openExtChoices().
 */
final class ExtHost implements MenuHost, Page2 {
    static final String CLASS_NAME = "com.wlcp.hmi.SettingsEntry";

    private final SettingsPage owner;
    MenuExtension ext;
    String id = "?";
    boolean off;
    boolean inAttach;
    /** API 1 limits until an API 2 extension is attached. */
    int api = API;
    int rowLimit = MAX_ROWS;
    int choiceLimit = MAX_CHOICES;

    // entry
    boolean hasEntry;
    String entryLabel = "";
    String entryValue = "";
    boolean entryEnabled = true;
    Runnable onOpen;

    // page
    boolean open;
    String title = "";
    int rowCount;
    final int[] kinds = new int[MAX_ROWS_2];
    final String[] labels = new String[MAX_ROWS_2];
    final String[] values = new String[MAX_ROWS_2];
    final boolean[] enabled = new boolean[MAX_ROWS_2];
    final Runnable[] presses = new Runnable[MAX_ROWS_2];
    final ExtRow[] rows = new ExtRow[MAX_ROWS_2];
    Runnable onBack;
    String note = "";

    // popup: choices (listener) or confirm (onOk)
    String[] choices;
    int selected = -1;
    ChoiceListener listener;
    Runnable onOk;

    ExtHost(SettingsPage page) {
        owner = page;
    }

    /** Lookup and attach (MenuHook.attach, after our entry exists). Returns true when the extension is attached. */
    boolean load(String className) {
        Object made;
        try {
            made = Class.forName(className).newInstance();
        } catch (ClassNotFoundException missing) {
            return false;                       // package not installed: quiet
        } catch (Throwable error) {
            UiLog.log("ext lookup failed:", error);
            return false;
        }
        if (!(made instanceof MenuExtension)) {
            UiLog.log("ext skipped: not a MenuExtension", className);
            return false;
        }
        MenuExtension candidate = (MenuExtension) made;
        int api;
        try {
            api = candidate.apiVersion();
            id = String.valueOf(candidate.id());
        } catch (Throwable error) {
            UiLog.log("ext off:", error);
            return false;
        }
        if (MenuHook.extensionOff(id)) {
            UiLog.log(tag(" stays off until restart"));
            return false;
        }
        if (api != API && api != API_2) {
            UiLog.log(new StringBuffer(tag(" skipped: api ")).append(api).append(", host api ").append(API).append('-')
                    .append(API_2).toString());
            return false;
        }
        if (api == API_2) {
            // the extra row and popup slots must exist before the factory View.init (the list registers its items
            // there once); a failure keeps our page as it is and the extension on the API 1 limits (6 rows, 6
            // choices; addRow returns null beyond them, as the API allows), so its entry stays (WL review 2026-12-12)
            boolean grown = false;
            try {
                owner.growSlots(MAX_ROWS_2, MAX_CHOICES_2);
                grown = true;
            } catch (Throwable error) {
                UiLog.log(tag(" no room for api 2, api 1 limits:"), error);
            }
            this.api = API_2;
            if (grown) {
                rowLimit = MAX_ROWS_2;
                choiceLimit = MAX_CHOICES_2;
            }
        }
        UiLog.log(new StringBuffer(tag(" api ")).append(api).toString());
        ext = candidate;
        inAttach = true;
        try {
            ext.attach(this);
        } catch (Throwable error) {
            fail(error);
        } finally {
            inAttach = false;
        }
        return !off;
    }

    private String tag(String rest) {
        return new StringBuffer("ext ").append(id).append(rest).toString();
    }

    boolean active() {
        return ext != null && !off;
    }

    /** One Throwable from the extension: off until the next unit start, entry and page gone. */
    void fail(Throwable error) {
        if (off) {
            return;
        }
        off = true;
        MenuHook.setExtensionOff(id);
        UiLog.log(tag(" off:"), error);
        try {
            owner.extensionFailed();
        } catch (Throwable ignored) {
            // the page logs its own failures
        }
        open = false;
    }

    void runGuarded(Runnable r) {
        if (r == null || !active()) {
            return;
        }
        try {
            r.run();
        } catch (Throwable error) {
            fail(error);
        }
    }

    void refresh() {
        if (!active()) {
            return;
        }
        try {
            ext.refresh();
        } catch (Throwable error) {
            fail(error);
        }
    }

    /** Before we restore the factory widgets. */
    void detach() {
        open = false;
        if (ext == null) {
            return;
        }
        MenuExtension e = ext;
        ext = null;
        if (off) {
            return;
        }
        try {
            e.detach();
        } catch (Throwable error) {
            off = true;
            MenuHook.setExtensionOff(id);
            UiLog.log(tag(" off:"), error);
        }
    }

    void failure() {
        if (!active()) {
            return;
        }
        try {
            ext.failure();
        } catch (Throwable error) {
            fail(error);
        }
    }

    void chosen(int index) {
        ChoiceListener l = listener;
        Runnable ok = onOk;
        listener = null;
        onOk = null;
        choices = null;
        if (l != null) {
            if (!active()) {
                return;
            }
            try {
                l.chosen(index);
            } catch (Throwable error) {
                fail(error);
            }
        } else if (ok != null && index == 0) {
            note = "";
            runGuarded(ok);
        } else {
            note = "";
        }
    }

    // ---- MenuHost ----

    public Entry addEntry(String label, String value, Runnable open) {
        if (!inAttach || hasEntry || off) {
            return null;
        }
        entryLabel = label == null ? "" : label;
        entryValue = value == null ? "" : value;
        onOpen = open;
        try {
            owner.addExtensionEntry(entryLabel);
        } catch (Throwable error) {
            UiLog.log(tag(" entry not added:"), error);
            return null;
        }
        hasEntry = true;
        return new ExtEntry();
    }

    public Page openPage(String newTitle) {
        if (!active() || !hasEntry) {
            return null;
        }
        title = newTitle == null ? "" : newTitle;
        rowCount = 0;
        for (int i = 0; i < MAX_ROWS_2; i++) {
            rows[i] = null;
            presses[i] = null;
        }
        onBack = null;
        note = "";
        choices = null;
        listener = null;
        onOk = null;
        open = true;
        owner.showExtensionPage();
        return this;
    }

    public boolean canPost() {
        return false;
    }

    public void post(Runnable r) {
    }

    public void log(String line) {
        UiLog.log(new StringBuffer(tag(": ")).append(line).toString());
    }

    // ---- Page ----

    public Row addRow(int kind, String label, String value, Runnable onPress) {
        if (!open || rowCount >= rowLimit || kind < TEXT || kind > CHOICE) {
            return null;
        }
        int i = rowCount++;
        kinds[i] = kind;
        labels[i] = label == null ? "" : label;
        values[i] = value == null ? "" : value;
        enabled[i] = true;
        presses[i] = kind == TEXT ? null : onPress;
        rows[i] = new ExtRow(i);
        owner.extensionChanged();
        return rows[i];
    }

    public void setChoices(Row r, String[] items, int current, ChoiceListener l) {
        if (!open || !(r instanceof ExtRow) || items == null || items.length == 0) {
            return;
        }
        int row = ((ExtRow) r).index;
        if (row >= rowCount || rows[row] != r) {
            return;
        }
        int n = Math.min(items.length, choiceLimit);
        choices = new String[n];
        for (int i = 0; i < n; i++) {
            choices[i] = items[i] == null ? "" : items[i];
        }
        selected = current >= 0 && current < n ? current : -1;
        listener = l;
        onOk = null;
        owner.openExtensionChoices(row);
    }

    public void confirm(String text, String ok, String cancel, Runnable okAction) {
        if (!open) {
            return;
        }
        note = text == null ? "" : text;
        choices = new String[] {ok == null ? "OK" : ok, cancel == null ? "Cancel" : cancel};
        selected = -1;
        listener = null;
        onOk = okAction;
        owner.openExtensionChoices(-1);
    }

    public void reveal(Row r) {
        if (!open || !(r instanceof ExtRow) || !((ExtRow) r).live()) {
            return;
        }
        owner.revealRow(((ExtRow) r).index);
    }

    public void onBack(Runnable r) {
        onBack = r;
    }

    public void close() {
        if (open) {
            open = false;
            owner.closeExtensionPage();
        }
    }

    public boolean isOpen() {
        return open && active();
    }

    // ---- Entry and Row handles ----

    private final class ExtEntry implements Entry {
        public void setValue(String v) {
            entryValue = v == null ? "" : v;
        }

        public void setEnabled(boolean on) {
            entryEnabled = on;
        }
    }

    final class ExtRow implements Row {
        final int index;

        ExtRow(int i) {
            index = i;
        }

        boolean live() {
            return open && index < rowCount && rows[index] == this;
        }

        public void setLabel(String s) {
            if (live()) {
                labels[index] = s == null ? "" : s;
                owner.extensionChanged();
            }
        }

        public void setValue(String s) {
            if (live()) {
                values[index] = s == null ? "" : s;
                owner.extensionChanged();
            }
        }

        public void setEnabled(boolean on) {
            if (live()) {
                enabled[index] = on;
                owner.extensionChanged();
            }
        }
    }
}
