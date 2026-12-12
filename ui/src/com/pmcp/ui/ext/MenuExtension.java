/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui.ext;

/**
 * A settings page of another package in App-Connect -> Settings, next to the pmcp entry (API 1: one entry, one page,
 * one popup). pmcp-ui looks up com.wlcp.hmi.SettingsEntry by name, creates it with its empty constructor and uses it
 * only when apiVersion() is MenuHost.API (API 1) or MenuHost.API_2 (API 2, scrolling pages: see Page2). Every call
 * is made on the HMI thread inside pmcp-ui's callbacks and wrapped in catch (Throwable): one Throwable logs
 * "ext <id> off: <throwable>", removes the entry and nothing of the extension is called again until the next unit
 * start.
 */
public interface MenuExtension {
    /** MenuHost.API (API 1) or MenuHost.API_2 (API 2): the API this class was written for. */
    int apiVersion();

    /** Short id for the log and Pages.open, e.g. "wlcp". */
    String id();

    /** The setup view was built (every init, also deinit -> init without a new setup): add the entry here. */
    void attach(MenuHost host);

    /** The setup view was activated (shown again). */
    void refresh();

    /** deinit/destroy of the setup view: drop every Entry, Page and Row reference. Called before pmcp-ui restores the
     *  factory widgets. */
    void detach();

    /** The factory reported a lifecycle error on the view: stop until the next attach. */
    void failure();
}
