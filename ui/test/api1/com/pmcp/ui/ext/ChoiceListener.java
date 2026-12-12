/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui.ext;

/** A tap on item index of a popup opened with Page.setChoices. */
public interface ChoiceListener {
    void chosen(int index);
}
