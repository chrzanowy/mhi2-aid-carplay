/* SPDX-License-Identifier: GPL-3.0-or-later. Host test only: a fake WL extension for pmcp-ui's extension point. */
package com.wlcp.hmi;

import com.pmcp.ui.ext.ChoiceListener;
import com.pmcp.ui.ext.Entry;
import com.pmcp.ui.ext.MenuExtension;
import com.pmcp.ui.ext.MenuHost;
import com.pmcp.ui.ext.Page;
import com.pmcp.ui.ext.Row;

public final class SettingsEntry implements MenuExtension {
    /** 0: other API (skipped), 1: normal, 2: a row press throws. */
    public static int mode;
    public static int attaches, detaches, refreshes, oks, chosen = -1;
    public static StringBuffer calls = new StringBuffer();

    MenuHost host;
    Entry entry;
    Page page;
    Row audio;

    public int apiVersion() {
        return mode == 0 ? 99 : MenuHost.API;
    }

    public String id() {
        return "wlcp";
    }

    public void attach(MenuHost h) {
        attaches++;
        host = h;
        entry = h.addEntry("Wireless CarPlay", "on", new Runnable() {
            public void run() {
                open();
            }
        });
        calls.append("attach second-entry=").append(h.addEntry("x", "y", null) == null).append(';');
    }

    void open() {
        page = host.openPage("Wireless CarPlay");
        page.addRow(Page.TEXT, "Status", "Connected", null);
        page.addRow(Page.BUTTON, "Forget phone", "", new Runnable() {
            public void run() {
                if (mode == 2) {
                    throw new IllegalStateException("boom");
                }
                page.confirm("Forget this phone?", "Forget", "Cancel", new Runnable() {
                    public void run() {
                        oks++;
                    }
                });
            }
        });
        audio = page.addRow(Page.CHOICE, "Audio", "On", new Runnable() {
            public void run() {
                page.setChoices(audio, new String[] {"On", "Off"}, 0, new ChoiceListener() {
                    public void chosen(int i) {
                        chosen = i;
                        audio.setValue(i == 0 ? "On" : "Off");
                    }
                });
            }
        });
        page.onBack(new Runnable() {
            public void run() {
                calls.append("back;");
                page.close();
            }
        });
        host.log("page open");
    }

    public void refresh() {
        refreshes++;
    }

    public void detach() {
        detaches++;
        calls.append("detach open=").append(page != null && page.isOpen()).append(';');
        page = null;
        entry = null;
        host = null;
    }

    public void failure() {
        calls.append("failure;");
    }
}
