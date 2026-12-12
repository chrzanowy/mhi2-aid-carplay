/* SPDX-License-Identifier: GPL-3.0-or-later. Host test only: a fake API 2 extension (a CarPlay consent list). */
package com.wlcp.hmi;

import com.pmcp.ui.ext.ChoiceListener;
import com.pmcp.ui.ext.Entry;
import com.pmcp.ui.ext.MenuExtension;
import com.pmcp.ui.ext.MenuHost;
import com.pmcp.ui.ext.Page;
import com.pmcp.ui.ext.Page2;
import com.pmcp.ui.ext.Row;

public final class ConsentListEntry implements MenuExtension {
    public static int rowsAsked = 12;
    public static int api = MenuHost.API_2;
    public static int chosenRow = -1, chosen = -1, presses;
    public static Row[] rows;
    public static Page2 page;
    public static Row extra;      // addRow beyond the limit (null expected)
    public static String[] lastChoices;

    MenuHost host;
    Entry entry;

    public int apiVersion() {
        return api;
    }

    public String id() {
        return "consent";
    }

    public void attach(MenuHost h) {
        host = h;
        entry = h.addEntry("CarPlay consent list", "", new Runnable() {
            public void run() {
                open();
            }
        });
    }

    void open() {
        Page p = host.openPage("CarPlay consent list");
        page = p instanceof Page2 ? (Page2) p : null;
        rows = new Row[rowsAsked];
        for (int i = 0; i < rowsAsked; i++) {
            final int index = i;
            rows[i] = p.addRow(i == 0 ? Page.TEXT : Page.CHOICE, "Phone " + (i + 1), "Allowed", new Runnable() {
                public void run() {
                    presses++;
                    String[] items = new String[14];
                    for (int k = 0; k < items.length; k++) {
                        items[k] = "Choice " + (k + 1);
                    }
                    lastChoices = items;
                    page.setChoices(rows[index], items, 10, new ChoiceListener() {
                        public void chosen(int c) {
                            chosenRow = index;
                            chosen = c;
                            rows[index].setValue("Choice " + (c + 1));
                        }
                    });
                }
            });
        }
        extra = p.addRow(Page.TEXT, "over", "the limit", null);
    }

    public void refresh() {
    }

    public void detach() {
        host = null;
        entry = null;
        page = null;
    }

    public void failure() {
    }
}
