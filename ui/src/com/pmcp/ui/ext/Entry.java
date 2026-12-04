/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui.ext;

/** The extension's entry in the setup list. */
public interface Entry {
    /** API 1 shows the label only; the value is kept for later APIs. */
    void setValue(String v);

    void setEnabled(boolean on);
}
