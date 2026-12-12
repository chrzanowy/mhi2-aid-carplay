/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui.ext;

/**
 * API 2 page (MenuHost.API_2): the same page as Page, with more rows and more popup items. Rows are items of a
 * native scrolling list (touch drag; the list moves rotary focus through the rows and scrolls the focused row into
 * view). Up to six rows fit on the screen without scrolling, as in API 1. With more rows the list keeps the note line
 * under it and scrolls; the factory scroll bar of the setup view is shown next to it when the view has one.
 * A popup with more than six items scrolls the same way.
 *
 * Only an extension whose apiVersion() is MenuHost.API_2 gets these limits; the Page of an API 1 extension keeps
 * Page.MAX_ROWS and Page.MAX_CHOICES even though it is the same object.
 */
public interface Page2 extends Page {
    /** Rows per page in API 2 (addRow returns null beyond). */
    int MAX_ROWS_2 = 24;

    /** Popup items in API 2 (setChoices cuts the rest). */
    int MAX_CHOICES_2 = 16;

    /** Scrolls the list so that row r is fully visible (nothing when it already is, or r is not a row of this page).
     *  Rotary focus is not moved. */
    void reveal(Row r);
}
