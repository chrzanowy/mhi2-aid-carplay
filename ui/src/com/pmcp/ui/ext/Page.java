/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui.ext;

/** The extension page: up to MAX_ROWS rows in the native settings row look and one native drop-down popup. API 2
 *  (MenuHost.API_2) raises both limits, see Page2. */
public interface Page {
    int TEXT = 0;
    int BUTTON = 1;
    int CHOICE = 2;
    int MAX_ROWS = 6;
    int MAX_CHOICES = 6;

    /** TEXT: label and value, no action. BUTTON: onPress on a tap. CHOICE: onPress on a tap (call setChoices there to
     *  open the popup). Returns null beyond MAX_ROWS or for an unknown kind. */
    Row addRow(int kind, String label, String value, Runnable onPress);

    /** Opens the drop-down popup for this row: items (at most MAX_CHOICES; more are cut), selected = the current one
     *  (-1 none). l.chosen(i) runs on a tap of item i; the popup closes first. A tap outside closes it, no call. */
    void setChoices(Row r, String[] items, int selected, ChoiceListener l);

    /** A question in the note line under the rows plus the popup with two items, ok and cancel. onOk runs on ok. */
    void confirm(String text, String ok, String cancel, Runnable onOk);

    /** The back button in the page headline (API 1: not the hardware back key). Without a handler, back closes the
     *  page. */
    void onBack(Runnable r);

    /** Closes the page (back to the setup list). */
    void close();

    boolean isOpen();
}
