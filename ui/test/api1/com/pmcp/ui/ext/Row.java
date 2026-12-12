/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui.ext;

/** One row of the extension page. */
public interface Row {
    void setLabel(String s);

    void setValue(String s);

    /** A disabled row is drawn grey and ignores taps. */
    void setEnabled(boolean on);
}
