/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Based on org.omonob.cpmap.ui.IndependentMenuViewBridge from omonob/MHI2-Carplay-Maps (src/vc-menu, commit 5ba6f7f,
 * GPL-3.0), the "Virtual Cockpit settings" page in App-Connect > Settings. Changes for pmcp: only the 1280x640 VW skin
 * path (MU1161 HIGH_GP_VW_Skin_A), rows come from Setting objects, one note line under the rows instead of the
 * confirmation popup, a guarded detach that restores each part separately, and no font, profile or language tables.
 */
package com.pmcp.ui;

import de.vw.mib.widgets.Container;
import de.vw.mib.widgets.WidgetList;
import de.vw.mib.widgets.controller.DefaultInactiveAreaController;
import de.vw.mib.widgets.controller.DefaultListItemController;
import de.vw.mib.widgets.controller.DefaultPushButtonController;
import de.vw.mib.widgets.controller.DefaultPushUpController;
import de.vw.mib.widgets.controller.DefaultWidgetListController;
import de.vw.mib.widgets.event.OutEventListener;
import de.vw.mib.widgets.interfaces.WidgetCloneFactory;
import de.vw.mib.widgets.interfaces.WidgetCloneable;
import de.vw.mib.widgets.models.AbstractButtonModel;
import de.vw.mib.widgets.models.AbstractTextModel;
import de.vw.mib.widgets.models.ButtonModel;
import de.vw.mib.widgets.models.ContainerModel;
import de.vw.mib.widgets.models.DropDownButtonModel;
import de.vw.mib.widgets.models.DropDownModel;
import de.vw.mib.widgets.models.InactiveAreaModel;
import de.vw.mib.widgets.models.ListItemModel;
import de.vw.mib.widgets.models.PushUpModel;
import de.vw.mib.widgets.models.ScrollbarModel;
import de.vw.mib.widgets.models.TemplateListModel;
import de.vw.mib.widgets.models.TextAreaModel;
import de.vw.mib.widgets.models.ViewModel;
import de.vw.mib.widgets.models.WidgetListModel;
import de.vw.mib.widgets.models.WidgetModel;
import de.vw.mib.widgets.ui.ContainerUI;
import de.vw.mib.widgets.ui.WidgetUI;
import java.lang.reflect.Array;
import java.lang.reflect.Method;
import java.util.Enumeration;
import java.util.Hashtable;
import java.util.Vector;

/**
 * A native-looking settings page laid over the factory App-Connect setup view (SMI_SETUP_MAIN). Nothing new is loaded
 * from the skin: every widget is a clone of a factory widget of the same view (found by its targetId), with our own
 * controllers and listeners. The factory widgets themselves are never changed, except two lists of children (the
 * setup list gets one more entry, the view gets the page and the popup) and the setup list's clone factory; detach puts
 * back exactly the original arrays and factory.
 *
 * Every lookup happens before the first change. A missing donor, an unexpected type or another canvas size throws in
 * the constructor and the view stays factory (MenuHook logs it).
 *
 * Rows (ui/SCROLLING.md): each row is the cloned selector inside a static ListItem of a WidgetList that is a shallow
 * clone of the factory setup list (its look and scroll physics, no list control, no clone factory), the same
 * arrangement as the choice popup. Up to FIT_ROWS rows the list is exactly as tall as its rows and nothing scrolls (the
 * old fixed layout, 91 px pitch). With more rows the list is SCROLL_HEIGHT tall, scrolls by touch drag, moves rotary
 * focus row by row and scrolls the focused row into view; a clone of the factory scroll bar (when the view has one)
 * shows the position. A list registers its items only in the factory View.init, so every slot exists before it:
 * ROW_SLOTS / CHOICE_SLOTS by default, up to MAX_ROWS / MAX_CHOICES when an API 2 extension asks (growSlots).
 */
final class SettingsPage {
    // targetIds of the donors in Resources/skin1/viewhandler.zip:Ssm_5458.jxe (each present once, MU1161 and MU1367)
    static final int ID_SETUP_LIST = 47234883;     // WidgetList with the App-Connect setup entries
    static final int ID_GREY_BAR = 56030257;       // the visible grey bar image of a row (row width and height)
    static final int ID_SELECTOR = 40267630;       // DropDownButton "connection type" (row look, popup, touch layer)
    static final int ID_PLAIN_ENTRY = 4894361;     // button of the SelectDevice entry (our entry in the setup list)
    static final int ID_BACKGROUND = 69892873;     // view background image
    static final int ID_HEADLINE = 19482720;       // headline with title and back button
    static final int ID_FRAME = 96892073;          // line under the headline
    static final String ENTRY_TEXT = "AID navigation configuration";
    static final int MAX_CHOICES = com.pmcp.ui.ext.Page2.MAX_CHOICES_2;  // popup slots at most (API 2)
    static final int CHOICE_SLOTS = com.pmcp.ui.ext.Page.MAX_CHOICES;     // popup slots made by default
    static final int MAX_ROWS = com.pmcp.ui.ext.Page2.MAX_ROWS_2;        // row slots at most (API 2)
    static final int ROW_SLOTS = com.pmcp.ui.ext.Page.MAX_ROWS;           // row slots made by default
    static final int FIT_ROWS = 6;          // rows shown without scrolling: 6 * 91 = 546 <= PANEL_HEIGHT
    static final int FIT_CHOICES = 6;       // popup items shown without scrolling (the API 1 maximum)
    static final int VIEW_WIDTH = 1280;
    static final int VIEW_HEIGHT = 640;
    static final int ROW_PITCH = 91;
    static final int PANEL_X = 30;
    static final int PANEL_Y = 84;
    static final int PANEL_HEIGHT = 549;
    static final int SCROLL_HEIGHT = PANEL_HEIGHT - 120;   // list viewport with more than FIT_ROWS rows: note under it
    static final int NOTE_HEIGHT = 100;     // the note under the rows (two lines)

    static final int ACTION_ROW = 1000;     // 1000 .. 1000+MAX_ROWS-1
    static final int ACTION_CHOICE = 2000;  // 2000 .. 2000+MAX_CHOICES-1
    static final int ACTION_DISMISS = 20;
    static final int ACTION_OPEN = 60;
    static final int ACTION_BACK = 61;
    static final int ACTION_EXT_OPEN = 62;
    static final int ACTION_PAGE_TOUCH = 90;

    private final Setting[] settings;
    private final ViewModel view;
    private final WidgetModel stockList;
    private final WidgetModel stockReference;
    private final WidgetModel[] originalStockChildren;
    private final WidgetModel[] originalViewChildren;
    private final WidgetCloneFactory originalCloneFactory;
    private final int stockHeight;

    /** Host test only (TestUi): makes our entry clone fail. */
    static boolean failCloneForTest;
    /** Host test only (TestUi): makes growSlots fail. */
    static boolean failGrowForTest;
    private final ListItemModel entryItem;
    private final WidgetModel entryDonor;
    private final WidgetModel rowDonor;
    private final WidgetModel itemDonor;
    private final TextAreaModel entryLabel;
    private final Vector entryClones = new Vector();
    private final Container page;
    private final Container panel;
    private final TextAreaModel pageTitle;
    private final TextAreaModel note;
    private final WidgetList rowList;
    private final ScrollbarModel scrollbar;     // null: the view has no factory scroll bar to clone
    private final Container scrollbarBox;       // holds the scroll bar; shown only while the rows scroll
    // row slots (growSlots replaces the arrays, only before the factory View.init)
    private ListItemModel[] rowItems;
    private ButtonModel[] rows;
    private TextAreaModel[] names;
    private TextAreaModel[] values;
    private boolean slotsSealed;

    private final Container popup;
    private final DropDownModel popupBackground;
    private final WidgetList choiceList;
    private ListItemModel[] choiceItems;
    private ButtonModel[] options;
    private TextAreaModel[] optionLabels;

    private final Vector listeners = new Vector();
    private final Hashtable cloneListeners = new Hashtable();
    private final Hashtable copies = new Hashtable();
    private int nextId = 1049000000;
    private int activeRow = -1;
    private String noteText = "";
    private boolean attached;
    // extension point API 1 (ExtHost): one more entry in the setup list, its page drawn with our rows and popup
    private final ExtHost ext = new ExtHost(this);
    private ListItemModel extEntryItem;
    private TextAreaModel extEntryLabel;
    private final Vector extEntryClones = new Vector();
    private boolean extPopup;

    SettingsPage(ViewModel target, Setting[] rowSettings) throws Exception {
        view = target;
        settings = rowSettings;
        if (view.get_width() != VIEW_WIDTH || view.get_height() != VIEW_HEIGHT) {
            throw new IllegalStateException(new StringBuffer("Unsupported canvas ").append(view.get_width()).append('x')
                    .append(view.get_height()).toString());
        }
        if (settings.length < 1 || settings.length > MAX_ROWS) {
            throw new IllegalStateException("Row count");
        }
        int choiceSlots = CHOICE_SLOTS;
        for (int i = 0; i < settings.length; i++) {
            if (settings[i].count() < 1 || settings[i].count() > MAX_CHOICES) {
                throw new IllegalStateException("Choice count");
            }
            choiceSlots = Math.max(choiceSlots, settings[i].count());
        }

        // ---- every factory lookup first, nothing changed yet ----
        stockList = required(view, ID_SETUP_LIST);
        if (!(stockList instanceof WidgetList)) {
            throw new IllegalStateException("Setup list type");
        }
        stockReference = required(view, ID_GREY_BAR);
        originalStockChildren = ((ContainerModel) stockList).getChildren();
        originalViewChildren = view.getChildren();
        if (originalStockChildren == null || originalViewChildren == null) {
            throw new IllegalStateException("Factory children missing");
        }
        originalCloneFactory = ((TemplateListModel) stockList).getWidgetCloneFactory();
        if (originalCloneFactory == null) {
            throw new IllegalStateException("Native list clone factory missing");
        }
        stockHeight = stockList.get_height();
        rowDonor = required(view, ID_SELECTOR);
        if (!(rowDonor instanceof DropDownButtonModel) || !(rowDonor instanceof ButtonModel)) {
            throw new IllegalStateException("Selector type");
        }
        WidgetModel plainDonor = required(view, ID_PLAIN_ENTRY);
        DropDownModel dropDownDonor = ((DropDownButtonModel) rowDonor).get_dropDownRef();
        if (dropDownDonor == null || dropDownDonor.get_dropDownListRef() == null) {
            throw new IllegalStateException("OEM DropDown template missing");
        }
        if (!(dropDownDonor.get_dropDownListRef() instanceof WidgetList)) {
            throw new IllegalStateException("OEM DropDown list type");
        }
        InactiveAreaModel touchDonor = ((DropDownButtonModel) rowDonor).get_inactiveAreaRef();
        if (touchDonor == null) {
            throw new IllegalStateException("OEM inactive area missing");
        }
        itemDonor = findListItem(dropDownDonor.get_dropDownListRef());
        if (itemDonor == null || findButton(itemDonor) == null || find(findButton(itemDonor), "RowLabel") == null) {
            throw new IllegalStateException("OEM list item template missing");
        }
        entryDonor = ancestorListItem(plainDonor);
        if (!(entryDonor instanceof WidgetCloneable)) {
            throw new IllegalStateException("Native entry type");
        }
        WidgetModel backgroundDonor = required(view, ID_BACKGROUND);
        WidgetModel headlineDonor = required(view, ID_HEADLINE);
        WidgetModel frameDonor = required(view, ID_FRAME);
        if (!(headlineDonor instanceof ContainerModel) || find(headlineDonor, "TextLabel") == null
                || findButton(headlineDonor) == null) {
            throw new IllegalStateException("Headline template");
        }
        // optional: without a factory scroll bar the list still scrolls, only the position indicator is missing
        ScrollbarModel scrollbarDonor = findScrollbar(view, stockList);

        // ---- clones (still detached from the factory tree) ----
        // One real native list entry appended to the setup list. The factory entries are not renamed, hidden or resized.
        entryItem = (ListItemModel) cloneTree(entryDonor);
        ButtonModel entryButton = findButton(entryItem);
        entryLabel = (TextAreaModel) find(entryButton, "TextLabel");
        if (entryLabel == null) {
            throw new IllegalStateException("Native entry label missing");
        }
        prepareStaticItem(entryItem, entryButton);
        geometry(entryItem, 30, 0, 1139, 94);
        geometry(entryButton, 0, 0, 1139, 94);
        geometry(entryLabel, 30, 23, 1024, 47);
        resizeBackground(entryButton);
        push(entryButton, ACTION_OPEN);

        page = container("PMCP_SETTINGS_PAGE", 0, 0, VIEW_WIDTH, VIEW_HEIGHT);
        WidgetModel background = cloneTree(backgroundDonor);
        geometry(background, 0, 0, VIEW_WIDTH, VIEW_HEIGHT);
        // Full-screen layer under the rows: a touch outside them must not reach the factory widgets below the page.
        InactiveAreaModel pageTouch = (InactiveAreaModel) cloneTree(touchDonor);
        geometry(pageTouch, 0, 0, VIEW_WIDTH, VIEW_HEIGHT);
        pageTouch.set_exclusionArea(new de.vw.mib.graphics.Rectangle());
        DefaultInactiveAreaController pageTouchController = new DefaultInactiveAreaController();
        pageTouch.setController(pageTouchController);
        pageTouchController.setWidget(pageTouch);
        listen(pageTouch, pageTouchController, ACTION_PAGE_TOUCH);
        ContainerModel headline = (ContainerModel) cloneTree(headlineDonor);
        pageTitle = (TextAreaModel) find(headline, "TextLabel");
        push(findButton(headline), ACTION_BACK);
        WidgetModel frame = cloneTree(frameDonor);
        geometry(frame, 0, 82, VIEW_WIDTH, 16);
        panel = container("PMCP_SETTINGS_ROWS", PANEL_X, PANEL_Y, 1139, PANEL_HEIGHT);
        // The rows list: a shallow clone of the factory setup list (look, separators, scroll physics), static items only.
        rowList = (WidgetList) cloneNode(stockList);
        prepareStaticList(rowList, "PMCP_SETTINGS_LIST");
        rowList.set_padding(new de.vw.mib.graphics.Insets(0, 0, 0, 0));
        rowList.set_spacingVertical(0);       // pitch = item height = ROW_PITCH, as the old fixed layout
        rowList.set_spacingHorizontal(0);
        rowList.set_spacingPage(0);
        geometry(rowList, 0, 0, 1139, ROW_PITCH);
        DefaultWidgetListController rowListController = new DefaultWidgetListController();
        rowList.setController(rowListController);
        rowListController.setWidget(rowList);
        int slots = Math.max(settings.length, ROW_SLOTS);
        rowItems = new ListItemModel[slots];
        rows = new ButtonModel[slots];
        names = new TextAreaModel[slots];
        values = new TextAreaModel[slots];
        for (int i = 0; i < slots; i++) {
            makeRow(i, rowItems, rows, names, values);
        }
        rowList.setChildren(copy(rowItems));
        note = (TextAreaModel) cloneTree(entryLabel);
        normalizeText(note, 100, true);
        panel.setChildren(new WidgetModel[] {rowList, note});
        scrollbar = scrollbarDonor == null ? null : scrollbarFor(scrollbarDonor);
        scrollbarBox = container("PMCP_SCROLLBAR_BOX", scrollbar == null ? 0 : scrollbar.get_x(), PANEL_Y,
                scrollbar == null ? 1 : scrollbar.get_width(), ROW_PITCH);
        if (scrollbar != null) {
            scrollbar.set_x(0);
            scrollbar.set_y(0);
            scrollbarBox.setChildren(new WidgetModel[] {scrollbar});
        }
        scrollbarBox.set_visible(false);
        page.setChildren(new WidgetModel[] {background, pageTouch, frame, (WidgetModel) headline, panel, scrollbarBox});
        page.set_visible(false);

        popup = container("PMCP_CHOICE_POPUP", 0, 0, VIEW_WIDTH, VIEW_HEIGHT);
        InactiveAreaModel dismiss = (InactiveAreaModel) cloneTree(touchDonor);
        geometry(dismiss, 0, 0, VIEW_WIDTH, VIEW_HEIGHT);
        dismiss.set_exclusionArea(new de.vw.mib.graphics.Rectangle());
        DefaultInactiveAreaController dismissController = new DefaultInactiveAreaController();
        dismiss.setController(dismissController);
        dismissController.setWidget(dismiss);
        listen(dismiss, dismissController, ACTION_DISMISS);
        // The complete native DropDown graph (skin, insets, option pitch), never a stretched button.
        popupBackground = (DropDownModel) cloneTree(dropDownDonor);
        popupBackground.set_name("PMCP_DROPDOWN");
        popupBackground.set_closeAutomatically(false);
        popupBackground.set_closeMode(PushUpModel.CLOSEMODE_IMMEDIATE);
        // the factory drop-down is available and enabled on the unit; set it, so its list takes rotary events wherever
        popupBackground.set_availableInVariant(true);
        popupBackground.set_enabled(true);
        DefaultPushUpController popupController = new DefaultPushUpController();
        popupBackground.setController(popupController);
        popupController.setWidget(popupBackground);
        choiceList = (WidgetList) popupBackground.get_dropDownListRef();
        prepareStaticList(choiceList, "PMCP_CHOICES");
        choiceList.set_padding(new de.vw.mib.graphics.Insets(0, 0, 0, 0));
        choiceList.set_spacingVertical(-3);
        choiceList.set_spacingHorizontal(0);
        choiceList.set_spacingPage(0);
        choiceList.set_separatorMode(WidgetListModel.SEPARATOR_MODE_ENABLED);
        geometry(choiceList, 26, 23, 562, PANEL_HEIGHT);
        DefaultWidgetListController listController = new DefaultWidgetListController();
        choiceList.setController(listController);
        listController.setWidget(choiceList);
        choiceItems = new ListItemModel[choiceSlots];
        options = new ButtonModel[choiceSlots];
        optionLabels = new TextAreaModel[choiceSlots];
        for (int i = 0; i < choiceSlots; i++) {
            makeChoice(i, choiceItems, options, optionLabels);
        }
        choiceList.setChildren(copy(choiceItems));
        popupBackground.setChildren(new WidgetModel[] {choiceList});
        popup.setChildren(new WidgetModel[] {dismiss, popupBackground});
        popup.set_visible(false);
        fill();
    }

    /** One row slot: the cloned selector (our push event, no factory popup) in a static ListItem of the rows list. */
    private void makeRow(int i, ListItemModel[] items, ButtonModel[] buttons, TextAreaModel[] nameLabels,
            TextAreaModel[] valueLabels) throws Exception {
        ButtonModel row = (ButtonModel) cloneTree(rowDonor);
        TextAreaModel name = (TextAreaModel) find(row, "TextLabel");
        TextAreaModel value = (TextAreaModel) find(row, "CurrentConnectiontype");
        if (name == null || value == null) {
            throw new IllegalStateException("Exact selector labels missing");
        }
        // The native selector look with our own push event and popup; no link to the factory state machine.
        ((DropDownButtonModel) row).set_dropDownRef(null);
        ((DropDownButtonModel) row).set_inactiveAreaRef(null);
        ((DropDownButtonModel) row).set_openDropDown(false);
        geometry(row, 0, 0, 1139, stockReference.get_height());
        push(row, ACTION_ROW + i);
        // the item: a shallow clone of the factory entry's ListItem (no children copied), holding only our row
        ListItemModel item = (ListItemModel) cloneNode(entryDonor);
        item.set_name("PMCP_ROW_ITEM");
        ((ContainerModel) item).setChildren(new WidgetModel[] {row});
        prepareStaticItem(item, row);
        geometry(item, 0, 0, 1139, ROW_PITCH);
        items[i] = item;
        buttons[i] = row;
        nameLabels[i] = name;
        valueLabels[i] = value;
    }

    /** One popup slot: a clone of the factory drop-down item, our push event, a static ListItem. */
    private void makeChoice(int i, ListItemModel[] items, ButtonModel[] buttons, TextAreaModel[] labels)
            throws Exception {
        ListItemModel item = (ListItemModel) cloneTree(itemDonor);
        ButtonModel option = findButton(item);
        TextAreaModel label = option == null ? null : (TextAreaModel) find(option, "RowLabel");
        if (label == null) {
            throw new IllegalStateException("Native option label missing");
        }
        geometry(option, 0, 0, 562, 94);
        push(option, ACTION_CHOICE + i);
        item.set_name("PMCP_CHOICE_ITEM");
        item.set_limitation(-1);
        item.setListItemControl(null);
        item.set_dynamicIndex(-1);
        item.set_existenceFlags(null);
        item.set_subItemRefs(null);
        item.set_dummyContentRef(null);
        item.set_effectWidgetRefs(null);
        item.set_dynamicResizeWidgetRef(null);
        item.set_dynamicResizeDirection(ListItemModel.DYNAMICRESIZEDIRECTION_NONE);
        item.set_numberContainerRef(null);
        item.set_numberTextRef(null);
        item.set_selectable(true);
        item.set_draggable(false);
        item.set_lockable(false);
        item.set_selectedButtonRefs(new AbstractButtonModel[] {option});
        // The saved value belongs to the Setting, not to an ASL list: rotary focus (selected) and the current-value
        // mark (activated) stay separate.
        item.set_activatedButtonRefs(new AbstractButtonModel[0]);
        item.set_activatedIndex(-1);
        geometry(item, 0, i * ROW_PITCH, 562, 94);
        DefaultListItemController itemController = new DefaultListItemController();
        item.setController(itemController);
        itemController.setWidget(item);
        items[i] = item;
        buttons[i] = option;
        labels[i] = label;
    }

    /** The settings both our lists share: static ListItems, no ASL list control, stepless touch scrolling. */
    private static void prepareStaticList(WidgetList list, String name) {
        list.set_name(name);
        list.setListControl(null);
        list.setListItemTransfer(null);
        list.set_cursorImageRef(null);
        list.set_followItemRefs(null);
        list.set_letterScrollingIndicatorRef(null);
        list.set_letterScrollingTextRef(null);
        list.set_listControlEnabled(false);
        list.set_followMode(false);
        list.set_dragDropEnabled(false);
        list.set_letterScrollingEnabled(false);
        list.set_listViewObserverEnabled(false);
        list.set_dynamicItemSize(false);
        list.set_cyclicScrolling(false);
        list.set_interactive(true);
        list.set_orientation(WidgetListModel.ORIENTATION_VERTICAL);
        list.set_scrollTypeTouch(TemplateListModel.SCROLLTYPETOUCH_STEPLESS);
        list.set_scrollTypeRotary(TemplateListModel.SCROLLTYPEROTARY_LAST_ELEMENT);
        list.set_forwardPressDelay(120);
    }

    /** A clone of the factory scroll bar bound to our rows list, at the factory x, or null (logged) if unusable. */
    private ScrollbarModel scrollbarFor(ScrollbarModel donor) {
        try {
            int x = donor.getAbsX();
            int width = donor.get_width();
            if (width < 1 || width > 60 || x < PANEL_X + 600 || x + width > VIEW_WIDTH) {
                UiLog.log(new StringBuffer("SCROLLBAR_SKIPPED x=").append(x).append(" w=").append(width).toString());
                return null;
            }
            ScrollbarModel clone = (ScrollbarModel) cloneTree(donor);
            clone.set_name("PMCP_SCROLLBAR");
            geometry(clone, x, 0, width, ROW_PITCH);    // x: moved into scrollbarBox by the constructor
            // a position indicator only: no controller, so it takes no touch (the page touch layer is under it)
            clone.set_adjustableWidgetRef(rowList);
            return clone;
        } catch (Throwable error) {
            UiLog.log("SCROLLBAR_SKIPPED", error);
            return null;
        }
    }

    /**
     * API 2 (ExtHost.load, inside MenuHook.attach, before the factory View.init): more row and popup slots. Builds
     * every new widget first and replaces the arrays and list children only then; after the factory View.init a
     * list ignores new children, so later calls throw.
     */
    void growSlots(int rowCount, int choiceCount) throws Exception {
        if (!attached || slotsSealed) {
            throw new IllegalStateException("slots fixed");
        }
        if (failGrowForTest) {
            throw new LinkageError("host test");
        }
        rowCount = Math.min(rowCount, MAX_ROWS);
        choiceCount = Math.min(choiceCount, MAX_CHOICES);
        if (rowCount > rows.length) {
            ListItemModel[] items = new ListItemModel[rowCount];
            ButtonModel[] buttons = new ButtonModel[rowCount];
            TextAreaModel[] nameLabels = new TextAreaModel[rowCount];
            TextAreaModel[] valueLabels = new TextAreaModel[rowCount];
            System.arraycopy(rowItems, 0, items, 0, rows.length);
            System.arraycopy(rows, 0, buttons, 0, rows.length);
            System.arraycopy(names, 0, nameLabels, 0, rows.length);
            System.arraycopy(values, 0, valueLabels, 0, rows.length);
            for (int i = rows.length; i < rowCount; i++) {
                makeRow(i, items, buttons, nameLabels, valueLabels);
            }
            rowList.setChildren(copy(items));
            rowItems = items;
            rows = buttons;
            names = nameLabels;
            values = valueLabels;
        }
        if (choiceCount > choiceItems.length) {
            ListItemModel[] items = new ListItemModel[choiceCount];
            ButtonModel[] buttons = new ButtonModel[choiceCount];
            TextAreaModel[] labels = new TextAreaModel[choiceCount];
            System.arraycopy(choiceItems, 0, items, 0, choiceItems.length);
            System.arraycopy(options, 0, buttons, 0, choiceItems.length);
            System.arraycopy(optionLabels, 0, labels, 0, choiceItems.length);
            for (int i = choiceItems.length; i < choiceCount; i++) {
                makeChoice(i, items, buttons, labels);
            }
            choiceList.setChildren(copy(items));
            choiceItems = items;
            options = buttons;
            optionLabels = labels;
        }
        fill();
        UiLog.log(new StringBuffer("SLOTS rows=").append(rows.length).append(" choices=").append(choiceItems.length)
                .toString());
    }

    /**
     * The only changes to the factory tree, done last. Called from MenuHook at the start of AbstractViewHandler.init(),
     * before the factory View.init(): its initialization then builds list caches and touch delegation for our widgets
     * too, once, like for its own. If one of the three changes fails, the ones already done are undone.
     */
    void attach() {
        try {
            ((TemplateListModel) stockList).setWidgetCloneFactory(new EntryCloneFactory());
            ((ContainerModel) stockList).setChildren(append(originalStockChildren, entryItem));
            view.setChildren(append(append(originalViewChildren, page), popup));
            attached = true;
        } catch (Throwable error) {
            // also a LinkageError: never leave our clone factory or entry in a list that is not in MenuHook's table
            detach();
            throw new IllegalStateException(new StringBuffer("attach rolled back: ").append(error).toString());
        }
        UiLog.log(new StringBuffer("PAGE_ATTACHED rows=").append(settings.length)
                .append(" entries=").append(originalStockChildren.length).append("+1").toString());
    }

    /** Puts back the factory arrays and clone factory; each step on its own, so one failure does not skip the rest. */
    void detach() {
        int failures = 0;
        try {
            ext.detach();
        } catch (Throwable error) {
            failures++;
        }
        for (int i = 0; i < listeners.size(); i++) {
            if (!removeListener(listeners.elementAt(i))) {
                failures++;
            }
        }
        try {
            view.setChildren(originalViewChildren);
        } catch (Throwable error) {
            failures++;
            UiLog.log("DETACH_VIEW_FAILED", error);
        }
        try {
            ((ContainerModel) stockList).setChildren(originalStockChildren);
        } catch (Throwable error) {
            failures++;
            UiLog.log("DETACH_LIST_FAILED", error);
        }
        try {
            ((TemplateListModel) stockList).setWidgetCloneFactory(originalCloneFactory);
        } catch (Throwable error) {
            failures++;
            UiLog.log("DETACH_FACTORY_FAILED", error);
        }
        try {
            stockList.set_height(stockHeight);
        } catch (Throwable error) {
            failures++;
        }
        attached = false;
        UiLog.log(new StringBuffer("PAGE_DETACHED failures=").append(failures).toString());
    }

    private static boolean removeListener(Object listener) {
        try {
            Action action = (Action) listener;
            action.controller.removeOutEventListener(action);
            return true;
        } catch (Throwable error) {
            return false;
        }
    }

    /** AbstractViewHandler.activate() finished: the view is shown again, start from the factory list. */
    void activated() throws Exception {
        if (!attached) {
            return;
        }
        closePopup();
        ext.open = false;
        page.set_visible(false);
        stockList.set_height(stockHeight);
        fill();
        ((WidgetListModel) stockList).validateList();
        entryItem.repaint();
        ext.refresh();
    }

    int listenerCount() {
        return listeners.size();
    }

    boolean isAttached() {
        return attached;
    }

    boolean isPageVisible() {
        return page.is_visible();
    }

    boolean isPopupVisible() {
        return popup.is_visible();
    }

    String noteText() {
        return noteText;
    }

    String rowValue(int row) {
        return values[row].get_text();
    }

    ListItemModel entry() {
        return entryItem;
    }

    ListItemModel extEntry() {
        return extEntryItem;
    }

    boolean rowVisible(int row) {
        return row < rowItems.length && rowItems[row].is_visible();
    }

    int rowSlots() {
        return rows.length;
    }

    int choiceSlots() {
        return choiceItems.length;
    }

    WidgetList rowList() {
        return rowList;
    }

    WidgetList choiceList() {
        return choiceList;
    }

    ScrollbarModel scrollbar() {
        return scrollbar;
    }

    boolean noteVisible() {
        return note.is_visible();
    }

    String choiceText(int i) {
        return i < choiceItems.length && choiceItems[i].is_visible() ? optionLabels[i].get_text() : null;
    }

    String rowName(int row) {
        return names[row].get_text();
    }

    String titleText() {
        return pageTitle.get_text();
    }

    /** Texts and the geometry the factory layout may have changed during init/activate. */
    private void fill() {
        entryLabel.set_text(ENTRY_TEXT);
        entryLabel.set_alignmentHorizontal(AbstractTextModel.ALIGNMENTHORIZONTAL_LEFT);
        entryLabel.invalidate();
        pageTitle.set_text(ext.open && ext.active() ? ext.title : ENTRY_TEXT);
        pageTitle.set_alignmentHorizontal(AbstractTextModel.ALIGNMENTHORIZONTAL_LEFT);
        pageTitle.invalidate();
        for (int i = 0; i < entryClones.size(); i++) {
            TextAreaModel label = (TextAreaModel) find((WidgetModel) entryClones.elementAt(i), "TextLabel");
            if (label != null) {
                label.set_text(ENTRY_TEXT);
                label.invalidate();
            }
        }
        if (extEntryLabel != null) {
            extEntryLabel.set_text(ext.entryLabel);
            extEntryLabel.set_alpha(ext.entryEnabled ? 255 : 96);
            extEntryLabel.set_alignmentHorizontal(AbstractTextModel.ALIGNMENTHORIZONTAL_LEFT);
            extEntryLabel.invalidate();
            for (int i = 0; i < extEntryClones.size(); i++) {
                TextAreaModel label = (TextAreaModel) find((WidgetModel) extEntryClones.elementAt(i), "TextLabel");
                if (label != null) {
                    label.set_text(ext.entryLabel);
                    label.invalidate();
                }
            }
        }
        int width = stockReference.get_width();
        int height = stockReference.get_height();
        if (PANEL_X + width > VIEW_WIDTH || width < 600 || height < 64 || height > 100) {
            throw new IllegalStateException("OEM grey-bar bounds invalid");
        }
        geometry(panel, PANEL_X, PANEL_Y, width, PANEL_HEIGHT);
        boolean extMode = ext.open && ext.active();
        int shown = extMode ? ext.rowCount : settings.length;
        // our own page keeps its note (hints, "Saved.", reasons): when the note no longer fits under the rows (five
        // rows since 2.2, issue #12) the rows scroll in SCROLL_HEIGHT; extension pages as before
        boolean scrolling = shown > FIT_ROWS || !extMode && shown * ROW_PITCH + 20 + NOTE_HEIGHT > PANEL_HEIGHT;
        int listHeight = scrolling ? SCROLL_HEIGHT : Math.max(shown, 1) * ROW_PITCH;
        place(rowList, 0, 0, width, listHeight);
        for (int i = 0; i < rows.length; i++) {
            // size only: the list UI sets x and y of its items when it draws (and the controller before a touch)
            rowItems[i].set_width(width);
            rowItems[i].set_height(ROW_PITCH);
            rowItems[i].set_visible(i < shown);
            place(rows[i], 0, 0, width, height);
            resizeBackground(rows[i]);
            names[i].set_x(30);
            names[i].set_width(510);
            values[i].set_x(600);
            values[i].set_width(447);
            WidgetModel arrow = find(rows[i], "ArrowGlowContainer");
            if (arrow != null) {
                arrow.set_x(1067);
            }
            WidgetModel separator = find(rows[i], "Separator");
            if (separator != null) {
                separator.set_x(569);
            }
            if (i >= shown) {
                names[i].set_text("");
                values[i].set_text("");
            } else if (extMode) {
                names[i].set_text(ext.labels[i]);
                values[i].set_text(ext.values[i]);
                boolean live = ext.enabled[i] && ext.kinds[i] != com.pmcp.ui.ext.Page.TEXT;
                names[i].set_alpha(ext.enabled[i] ? 255 : 96);
                values[i].set_alpha(ext.enabled[i] ? 255 : 96);
                if (arrow != null) {
                    arrow.set_visible(live);
                }
            } else {
                names[i].set_text(settings[i].label());
                values[i].set_text(valueText(settings[i]));
                names[i].set_alpha(255);
                values[i].set_alpha(255);
                if (arrow != null) {
                    arrow.set_visible(true);
                }
            }
            names[i].set_alignmentHorizontal(AbstractTextModel.ALIGNMENTHORIZONTAL_LEFT);
            values[i].set_alignmentHorizontal(AbstractTextModel.ALIGNMENTHORIZONTAL_LEFT);
            names[i].invalidate();
            values[i].invalidate();
            rows[i].repaint();
        }
        rowList.validateList();
        // the scroll bar only beside a list that scrolls: a page of up to FIT_ROWS rows looks as before
        scrollbarBox.set_height(listHeight);
        if (scrollbar != null) {
            scrollbar.set_height(listHeight);
        }
        scrollbarBox.set_visible(scrolling && scrollbar != null);
        int noteY = (scrolling ? SCROLL_HEIGHT : shown * ROW_PITCH) + 20;
        geometry(note, 30, noteY, width - 60, NOTE_HEIGHT);
        note.set_visible(noteY + NOTE_HEIGHT <= PANEL_HEIGHT);
        note.set_alignmentHorizontal(AbstractTextModel.ALIGNMENTHORIZONTAL_LEFT);
        if (extMode) {
            noteText = ext.note;
        }
        note.set_text(noteText);
        note.invalidate();
    }

    /** A new page (ours opened, or the extension's openPage): rows list back to the top, no rotary focus. */
    private void scrollTop() {
        rowList.setFocusedIndex(-1);    // else validateList puts rotary focus back on the last focused row
        rowList.set_selectedIndex(-1);
        rowList.resetListView();
        rowList.validateList();
    }

    /** Page2.reveal: scroll row i fully into view (top or bottom edge, whichever is nearer), focus unchanged. */
    void revealRow(int i) {
        try {
            if (!attached || i < 0 || i >= rows.length || !rowItems[i].is_visible()) {
                return;
            }
            rowList.validateList();
            if (i < rowList.getFirstFullyVisibleIndex()) {
                rowList.snap(i, 0);
            } else if (i > rowList.getLastFullyVisibleIndex()) {
                rowList.snap(i, 1);
            }
            rowList.validateList();
        } catch (Throwable error) {
            UiLog.log("REVEAL_FAILED", error);
        }
    }

    /**
     * A rotary event ("selectNext", "selectPrevious", "press", "release") for the page, as the factory view handler
     * hands it to its own list: to the open popup's list, else to the rows list. Their factory controllers move the
     * focus, scroll the focused row into view and turn press/release into a tap of the focused row. Returns false
     * when the page is not shown. Nothing calls this on the unit yet: the knob reaches only the factory view handler
     * (see ui/SCROLLING.md); host tests call it.
     */
    boolean rotary(String event) {
        try {
            if (!attached || !page.is_visible()) {
                return false;
            }
            WidgetList target = popup.is_visible() ? choiceList : rowList;
            return target.consumeHMIEvent(null, event);
        } catch (Throwable error) {
            UiLog.log("ROTARY_FAILED", error);
            return false;
        }
    }

    private static String valueText(Setting setting) {
        return setting.valueText();
    }

    /** The first non-null row hint (the trial row speaks only during a trial start). */
    private String openHint() {
        for (int i = 0; i < settings.length; i++) {
            String hint = settings[i].hint();
            if (hint != null) {
                return hint;
            }
        }
        return "";
    }

    private void setNote(String text) {
        noteText = text == null ? "" : text;
        note.set_text(noteText);
        note.invalidate();
    }

    private void openChoices(int row) {
        activeRow = row;
        Setting setting = settings[row];
        int count = setting.count();
        int current = setting.current();
        int fit = Math.min(count, FIT_CHOICES);
        choiceList.set_visible(true);
        choiceList.set_height(fit * ROW_PITCH + 3);
        popupBackground.set_height(fit * ROW_PITCH + 50);
        for (int i = 0; i < choiceItems.length; i++) {
            boolean visible = i < count;
            boolean allowed = visible && setting.blocked(i) == null;
            // A disabled native widget passes its tap to the dismiss layer: keep it enabled, draw it grey and refuse
            // it in action() (and again in the Setting).
            choiceItems[i].set_visible(visible);
            options[i].set_visible(visible);
            options[i].set_enabled(true);
            options[i].set_selected(false);
            optionLabels[i].set_text(visible ? setting.choice(i) : "");
            optionLabels[i].set_alpha(allowed ? 255 : 96);
            optionLabels[i].invalidate();
            options[i].repaint();
        }
        // Visibility changes initialize the native list viewport: show first, then set the position.
        popup.set_visible(true);
        choiceList.validateList();
        if (current >= 0) {
            choiceList.setActivatedIndex(current);
            choiceList.set_selectedIndex(current);
        }
        popupBackground.set_layoutAutomatically(true);
        popupBackground.setAutoLayoutArea(new de.vw.mib.graphics.Rectangle(0, PANEL_Y, VIEW_WIDTH, PANEL_HEIGHT));
        de.vw.mib.graphics.Rectangle anchor = new de.vw.mib.graphics.Rectangle();
        rows[row].getAbsBounds(anchor);
        popupBackground.setArrowDestinationArea(anchor);
        popupBackground.set_visible(true);
        choiceList.setViewportY(0);
        showChoice(current, fit);
        if (current >= 0) {
            // showing the drop-down re-validated the list and reset its rotary focus: put it on the current item
            choiceList.set_selectedIndex(current);
        }
        for (int i = 0; i < count; i++) {
            options[i].set_activated(i == current);
        }
        popup.repaint();
        UiLog.log(new StringBuffer("CHOICES_OPEN row=").append(row).append(" current=").append(current).toString());
    }

    /** A popup longer than FIT_CHOICES opens scrolled so that the current item is the last one shown. */
    private void showChoice(int current, int fit) {
        if (current >= fit) {
            choiceList.validateList();
            choiceList.disableAnimations();
            choiceList.snap(current, 1);
            choiceList.enableAnimations();
            choiceList.validateList();
        }
    }

    private void closePopup() {
        popupBackground.set_visible(false);
        popup.set_visible(false);
        activeRow = -1;
        extPopup = false;
    }

    private void choose(int choice) {
        Setting setting = settings[activeRow];
        if (choice >= setting.count()) {
            return;
        }
        String reason = setting.blocked(choice);
        closePopup();
        if (reason != null) {
            setNote(reason);
            UiLog.log("CHOICE_BLOCKED", reason);
            return;
        }
        try {
            setNote(setting.select(choice));
        } catch (Throwable error) {
            String message = error.getMessage();
            setNote(message == null || message.length() == 0 ? "Not saved." : message);
            UiLog.log("SAVE_FAILED", error);
        }
        fill();
    }

    /** Every touch of our widgets ends here, on the HMI thread. Nothing thrown leaves it. */
    void action(int action) {
        try {
            if (action == ACTION_OPEN) {
                noteText = "";
                fill();
                scrollTop();
                setNote(openHint());
                page.set_visible(true);
                page.repaint();
                UiLog.log("PAGE_OPEN");
            } else if (action == ACTION_EXT_OPEN) {
                if (ext.active() && ext.entryEnabled) {
                    UiLog.log("EXT_OPEN", ext.id);
                    ext.runGuarded(ext.onOpen);
                }
            } else if (ext.open && ext.active()) {
                extAction(action);
            } else if (action == ACTION_BACK) {
                closePopup();
                page.set_visible(false);
                UiLog.log("PAGE_CLOSE");
            } else if (action == ACTION_DISMISS) {
                closePopup();
            } else if (action >= ACTION_ROW && action < ACTION_ROW + settings.length) {
                fill();
                openChoices(action - ACTION_ROW);
            } else if (action >= ACTION_CHOICE && action < ACTION_CHOICE + choiceItems.length && activeRow >= 0) {
                choose(action - ACTION_CHOICE);
            }
        } catch (Throwable error) {
            UiLog.log("ACTION_FAILED", error);
            try {
                closePopup();
                setNote("Error, see /mnt/ota/pmcp/logs/pmcp-ui.log.");
            } catch (Throwable ignored) {
                // the page stays as it is; Back still works
            }
        }
    }

    // ---- extension point API 1 (ExtHost calls these on the HMI thread) ----

    /** MenuHook.attach, after attach(): look the extension up and let it add its entry. */
    void attachExtension(String className) {
        try {
            if (attached) {
                ext.load(className);
            }
        } finally {
            // MenuHook.attach ends right after this, then the factory View.init registers the list items
            slotsSealed = true;
        }
    }

    ExtHost extension() {
        return ext;
    }

    /** Any thread (reads plain fields only): an attached, enabled extension with this id. */
    boolean hasExtension(String id) {
        return attached && ext.active() && ext.hasEntry && ext.entryEnabled && id.equals(ext.id);
    }

    /** Pages.open: the extension's entry as if tapped. */
    boolean openExtension(String id) {
        if (!attached || !ext.active() || !ext.hasEntry || !ext.entryEnabled || !id.equals(ext.id)) {
            return false;
        }
        action(ACTION_EXT_OPEN);
        return ext.active();
    }

    /** ExtHost.addEntry, only inside the extension's attach (still before the factory View.init). */
    void addExtensionEntry(String label) throws Exception {
        if (!attached || extEntryItem != null) {
            throw new IllegalStateException("entry not possible now");
        }
        ListItemModel item = (ListItemModel) cloneTree(entryDonor);
        ButtonModel button = findButton(item);
        TextAreaModel text = (TextAreaModel) find(button, "TextLabel");
        if (text == null) {
            throw new IllegalStateException("Native entry label missing");
        }
        prepareStaticItem(item, button);
        geometry(item, 30, 0, 1139, 94);
        geometry(button, 0, 0, 1139, 94);
        geometry(text, 30, 23, 1024, 47);
        resizeBackground(button);
        text.set_text(label);
        push(button, ACTION_EXT_OPEN);
        ((ContainerModel) stockList).setChildren(append(append(originalStockChildren, entryItem), item));
        extEntryItem = item;
        extEntryLabel = text;
        UiLog.log("EXT_ENTRY_ADDED", label);
    }

    void showExtensionPage() {
        closePopup();
        fill();
        scrollTop();
        page.set_visible(true);
        page.repaint();
    }

    void extensionChanged() {
        if (ext.open && attached) {
            fill();
        }
    }

    void closeExtensionPage() {
        closePopup();
        page.set_visible(false);
        fill();
    }

    /** ExtHost.setChoices (row >= 0) or confirm (row -1): our native popup with the extension's items. */
    void openExtensionChoices(int row) {
        String[] items = ext.choices;
        int count = items.length;
        fill();
        activeRow = -1;
        extPopup = true;
        int fit = Math.min(count, FIT_CHOICES);
        choiceList.set_visible(true);
        choiceList.set_height(fit * ROW_PITCH + 3);
        popupBackground.set_height(fit * ROW_PITCH + 50);
        for (int i = 0; i < choiceItems.length; i++) {
            boolean visible = i < count;
            choiceItems[i].set_visible(visible);
            options[i].set_visible(visible);
            options[i].set_enabled(true);
            options[i].set_selected(false);
            optionLabels[i].set_text(visible ? items[i] : "");
            optionLabels[i].set_alpha(255);
            optionLabels[i].invalidate();
            options[i].repaint();
        }
        popup.set_visible(true);
        choiceList.validateList();
        if (ext.selected >= 0) {
            choiceList.setActivatedIndex(ext.selected);
            choiceList.set_selectedIndex(ext.selected);
        }
        popupBackground.set_layoutAutomatically(true);
        popupBackground.setAutoLayoutArea(new de.vw.mib.graphics.Rectangle(0, PANEL_Y, VIEW_WIDTH, PANEL_HEIGHT));
        de.vw.mib.graphics.Rectangle anchor = new de.vw.mib.graphics.Rectangle();
        (row >= 0 ? (WidgetModel) rows[row] : (WidgetModel) note).getAbsBounds(anchor);
        popupBackground.setArrowDestinationArea(anchor);
        popupBackground.set_visible(true);
        choiceList.setViewportY(0);
        showChoice(ext.selected, fit);
        if (ext.selected >= 0) {
            choiceList.set_selectedIndex(ext.selected);
        }
        for (int i = 0; i < count; i++) {
            options[i].set_activated(i == ext.selected);
        }
        popup.repaint();
    }

    /** One Throwable from the extension: its page closes and its entry leaves the setup list. */
    void extensionFailed() {
        if (ext.open || extPopup) {
            closePopup();
            page.set_visible(false);
        }
        if (extEntryItem != null && attached) {
            ((ContainerModel) stockList).setChildren(append(originalStockChildren, entryItem));
            extEntryItem = null;
            extEntryLabel = null;
            ((WidgetListModel) stockList).validateList();
        }
    }

    void extensionFailure() {
        ext.failure();
    }

    private void extAction(int action) {
        if (action == ACTION_BACK) {
            closePopup();
            ext.choices = null;
            if (ext.onBack != null) {
                ext.runGuarded(ext.onBack);
            } else {
                ext.close();
            }
        } else if (action == ACTION_DISMISS) {
            closePopup();
            ext.choices = null;
            ext.listener = null;
            ext.onOk = null;
            ext.note = "";
            fill();
        } else if (action >= ACTION_ROW && action < ACTION_ROW + ext.rowCount) {
            int i = action - ACTION_ROW;
            if (ext.enabled[i] && ext.kinds[i] != com.pmcp.ui.ext.Page.TEXT) {
                ext.runGuarded(ext.presses[i]);
            }
        } else if (action >= ACTION_CHOICE && action < ACTION_CHOICE + choiceItems.length && extPopup) {
            int choice = action - ACTION_CHOICE;
            if (ext.choices == null || choice >= ext.choices.length) {
                return;
            }
            closePopup();
            ext.chosen(choice);
            if (ext.open && ext.active()) {
                fill();
            }
        }
    }

    // ---- the setup list clones its entries (scrolling): ours is cloned here, the factory ones by the factory ----

    private final class EntryCloneFactory implements WidgetCloneFactory {
        public WidgetCloneable createWidgetCloneable(WidgetCloneable source) {
            if (source == extEntryItem && extEntryItem != null) {
                try {
                    ListItemModel item = (ListItemModel) cloneTree(extEntryItem);
                    ButtonModel button = findButton(item);
                    prepareStaticItem(item, button);
                    cloneListeners.put(item, push(button, ACTION_EXT_OPEN));
                    extEntryClones.addElement(item);
                    return (WidgetCloneable) item;
                } catch (Throwable error) {
                    UiLog.log("EXT_ENTRY_CLONE_FAILED factory entry instead, page off from the next start:", error);
                    MenuHook.turnOff();
                    return originalCloneFactory.createWidgetCloneable((WidgetCloneable) entryDonor);
                }
            }
            if (source != entryItem) {
                return originalCloneFactory.createWidgetCloneable(source);
            }
            try {
                if (failCloneForTest) {
                    throw new LinkageError("host test");
                }
                ListItemModel item = (ListItemModel) cloneTree(entryItem);
                ButtonModel button = findButton(item);
                prepareStaticItem(item, button);
                cloneListeners.put(item, push(button, ACTION_OPEN));
                entryClones.addElement(item);
                return (WidgetCloneable) item;
            } catch (Throwable error) {
                // called by the factory list on the HMI thread (View.init, scrolling): never throw from here. Fallback:
                // a factory clone of the factory entry our entry was copied from (valid clone data, destroyed by the
                // factory); that row is a duplicate of a factory entry, and the page is off from the next start.
                UiLog.log("ENTRY_CLONE_FAILED factory entry instead, page off from the next start:", error);
                MenuHook.turnOff();
                return originalCloneFactory.createWidgetCloneable((WidgetCloneable) entryDonor);
            }
        }

        public void destroyWidgetCloneable(WidgetCloneable clone) {
            if (entryClones.removeElement(clone) || extEntryClones.removeElement(clone)) {
                try {
                    Object listener = cloneListeners.remove(clone);
                    if (listener != null) {
                        removeListener(listener);
                        listeners.removeElement(listener);
                    }
                } catch (Throwable error) {
                    UiLog.log("ENTRY_CLONE_DESTROY_FAILED", error);
                }
                return;
            }
            originalCloneFactory.destroyWidgetCloneable(clone);
        }
    }

    private final class Action implements OutEventListener {
        final de.vw.mib.widgets.controller.WidgetController controller;
        final int code;

        Action(de.vw.mib.widgets.controller.WidgetController owner, int value) {
            controller = owner;
            code = value;
        }

        public void outHMIEventFired(String event) {
            if ("released".equals(event)) {
                action(code);
            }
        }

        public void outIntegerEventFired(String event, int value) {
        }

        public void outBooleanEventFired(String event, boolean value) {
        }

        public void outStringEventFired(String event, String value) {
        }

        public void outPointEventFired(String event, int a, int b, int c, int d) {
        }

        public void outListItemEventFired(String event, int a, int b, int c, int d, String text, long number) {
        }

        public void outSpellerEventFired(String event, String text, int a, int b, int c) {
        }
    }

    private Action listen(WidgetModel widget, de.vw.mib.widgets.controller.WidgetController controller, int code) {
        Action listener = new Action(controller, code);
        controller.addOutEventListener(listener);
        listeners.addElement(listener);
        return listener;
    }

    private Action push(ButtonModel button, int code) {
        DefaultPushButtonController controller = new DefaultPushButtonController();
        button.setController(controller);
        controller.setWidget(button);
        button.set_predictiveActivation(false);
        button.set_buttonMode(ButtonModel.BUTTONMODE_DEFAULT);
        button.set_interactive(true);
        return listen(button, controller, code);
    }

    private static void prepareStaticItem(ListItemModel item, ButtonModel button) {
        // one static item: no limitation (a limitation of 0 would make it count as no item at all)
        item.set_limitation(-1);
        item.setListItemControl(null);
        item.set_dynamicIndex(-1);
        item.set_existenceFlags(null);
        // The SelectDevice donor depends on a connected phone; our entry is always there and always works.
        item.set_visible(true);
        button.set_visible(true);
        item.set_enabled(true);
        button.set_enabled(true);
        button.set_interactive(true);
        item.set_availableInVariant(true);
        button.set_availableInVariant(true);
        item.set_subItemRefs(null);
        item.set_dummyContentRef(null);
        item.set_effectWidgetRefs(null);
        item.set_dynamicResizeWidgetRef(null);
        item.set_dynamicResizeDirection(ListItemModel.DYNAMICRESIZEDIRECTION_NONE);
        item.set_numberContainerRef(null);
        item.set_numberTextRef(null);
        item.set_activatedIndex(-1);
        item.set_selectable(true);
        item.set_draggable(false);
        item.set_lockable(false);
        item.set_selectedButtonRefs(new AbstractButtonModel[] {button});
        item.set_activatedButtonRefs(new AbstractButtonModel[0]);
        DefaultListItemController controller = new DefaultListItemController();
        item.setController(controller);
        controller.setWidget(item);
    }

    private Container container(String name, int x, int y, int w, int h) {
        Container result = new Container();
        ContainerUI ui = new ContainerUI();
        result.setUI(ui);
        ui.setWidget(result);
        result.set_name(name);
        result.set_targetId(nextId++);
        geometry(result, x, y, w, h);
        return result;
    }

    private static void geometry(WidgetModel widget, int x, int y, int w, int h) {
        widget.set_enabled(true);
        widget.set_visible(true);
        widget.set_availableInVariant(true);
        widget.set_layoutable(false);
        widget.set_alpha(255);
        widget.set_x(x);
        widget.set_y(y);
        widget.set_width(w);
        widget.set_height(h);
    }

    /** Position and size only (geometry() also forces visible, enabled and alpha). */
    private static void place(WidgetModel widget, int x, int y, int w, int h) {
        widget.set_x(x);
        widget.set_y(y);
        widget.set_width(w);
        widget.set_height(h);
    }

    private static WidgetModel[] copy(WidgetModel[] items) {
        WidgetModel[] result = new WidgetModel[items.length];
        System.arraycopy(items, 0, result, 0, items.length);
        return result;
    }

    private static void normalizeText(TextAreaModel text, int height, boolean multiline) {
        text.set_height(height);
        text.set_baselineOffset(0);
        text.set_lineSpacing(0);
        text.set_padding(new de.vw.mib.graphics.Insets(0, 0, 0, 0));
        text.set_alignmentVertical(multiline ? TextAreaModel.ALIGNMENTVERTICAL_TOP : TextAreaModel.ALIGNMENTVERTICAL_CENTER);
        text.set_lineBreakMode(multiline ? TextAreaModel.LINEBREAKMODE_WORD : TextAreaModel.LINEBREAKMODE_NONE);
        text.set_visualLineCount(multiline ? 2 : 1);
    }

    private static void resizeBackground(ButtonModel button) {
        WidgetModel image = find(button, "ScaleImage");
        if (image != null) {
            geometry(image, 0, 0, button.get_width(), button.get_height());
        }
    }

    private static WidgetModel[] append(WidgetModel[] original, WidgetModel added) {
        WidgetModel[] result = new WidgetModel[original.length + 1];
        System.arraycopy(original, 0, result, 0, original.length);
        result[original.length] = added;
        return result;
    }

    /** The scroll bar bound to the setup list, else the only scroll bar of the view, else null. */
    static ScrollbarModel findScrollbar(WidgetModel root, WidgetModel list) {
        Vector found = new Vector();
        collectScrollbars(root, found);
        for (int i = 0; i < found.size(); i++) {
            ScrollbarModel bar = (ScrollbarModel) found.elementAt(i);
            if (bar.get_adjustableWidgetRef() == list) {
                return bar;
            }
        }
        return found.size() == 1 ? (ScrollbarModel) found.elementAt(0) : null;
    }

    private static void collectScrollbars(WidgetModel root, Vector out) {
        if (root instanceof ScrollbarModel) {
            out.addElement(root);
        }
        if (root instanceof ContainerModel) {
            WidgetModel[] children = ((ContainerModel) root).getChildren();
            for (int i = 0; children != null && i < children.length; i++) {
                collectScrollbars(children[i], out);
            }
        }
    }

    private static ListItemModel ancestorListItem(WidgetModel widget) {
        for (int i = 0; i < 12 && widget != null; i++, widget = widget.getParent()) {
            if (widget instanceof ListItemModel) {
                return (ListItemModel) widget;
            }
        }
        throw new IllegalStateException("Native list-item ancestor missing");
    }

    private static WidgetModel required(WidgetModel root, int id) {
        WidgetModel result = findId(root, id);
        if (result == null) {
            throw new IllegalStateException(new StringBuffer("Missing stock template ").append(id).toString());
        }
        return result;
    }

    static WidgetModel findId(WidgetModel root, int id) {
        if (root.get_targetId() == id) {
            return root;
        }
        if (root instanceof ContainerModel) {
            WidgetModel[] children = ((ContainerModel) root).getChildren();
            for (int i = 0; children != null && i < children.length; i++) {
                WidgetModel result = findId(children[i], id);
                if (result != null) {
                    return result;
                }
            }
        }
        return null;
    }

    private static WidgetModel findListItem(WidgetModel root) {
        if (root instanceof ListItemModel) {
            return root;
        }
        if (root instanceof ContainerModel) {
            WidgetModel[] children = ((ContainerModel) root).getChildren();
            for (int i = 0; children != null && i < children.length; i++) {
                WidgetModel result = findListItem(children[i]);
                if (result != null) {
                    return result;
                }
            }
        }
        return null;
    }

    private static ButtonModel findButton(WidgetModel root) {
        if (root instanceof ButtonModel) {
            return (ButtonModel) root;
        }
        if (root instanceof ContainerModel) {
            WidgetModel[] children = ((ContainerModel) root).getChildren();
            for (int i = 0; children != null && i < children.length; i++) {
                ButtonModel result = findButton(children[i]);
                if (result != null) {
                    return result;
                }
            }
        }
        return null;
    }

    static WidgetModel find(WidgetModel root, String name) {
        if (name.equals(root.get_name())) {
            return root;
        }
        if (root instanceof ContainerModel) {
            WidgetModel[] children = ((ContainerModel) root).getChildren();
            for (int i = 0; children != null && i < children.length; i++) {
                WidgetModel result = find(children[i], name);
                if (result != null) {
                    return result;
                }
            }
        }
        return null;
    }

    /**
     * Deep copy of a factory widget subtree: same classes, every get_/is_ property copied through its set_ twin,
     * references inside the subtree remapped to the copies, a fresh UI object of the same class, a new targetId.
     */
    private WidgetModel cloneTree(WidgetModel source) throws Exception {
        copies.clear();
        collect(source);
        Enumeration keys = copies.keys();
        while (keys.hasMoreElements()) {
            WidgetModel from = (WidgetModel) keys.nextElement();
            WidgetModel to = (WidgetModel) copies.get(from);
            Method[] pairs = accessors(from.getClass());
            for (int i = 0; i < pairs.length; i += 2) {
                pairs[i + 1].invoke(to, new Object[] {remap(pairs[i].invoke(from, new Object[0]))});
            }
            to.set_name(from.get_name());
            to.set_targetId(nextId++);
            if (from.getUI() != null) {
                WidgetUI ui = (WidgetUI) from.getUI().getClass().newInstance();
                to.setUI(ui);
                ui.setWidget(to);
            }
            if (from instanceof ContainerModel) {
                ((ContainerModel) to).setChildren((WidgetModel[]) remap(((ContainerModel) from).getChildren()));
            }
            to.enablePropertyChanged();
        }
        return (WidgetModel) copies.get(source);
    }

    /**
     * Copy of one factory widget without its children: the same properties as cloneTree, every reference to another
     * widget becomes null (an array of them an array of nulls), a fresh UI object, a new targetId, no children. The
     * list run-time state (selected and first item index, item count) is not copied: the copy starts empty.
     */
    private WidgetModel cloneNode(WidgetModel source) throws Exception {
        copies.clear();
        WidgetModel to = (WidgetModel) source.getClass().newInstance();
        to.disablePropertyChanged();
        copies.put(source, to);
        Method[] pairs = accessors(source.getClass());
        for (int i = 0; i < pairs.length; i += 2) {
            String name = pairs[i].getName();
            if (name.equals("get_selectedIndex") || name.equals("get_firstItemIndex") || name.equals("get_itemCount")) {
                continue;
            }
            pairs[i + 1].invoke(to, new Object[] {remap(pairs[i].invoke(source, new Object[0]))});
        }
        to.set_name(source.get_name());
        to.set_targetId(nextId++);
        if (source.getUI() != null) {
            WidgetUI ui = (WidgetUI) source.getUI().getClass().newInstance();
            to.setUI(ui);
            ui.setWidget(to);
        }
        if (to instanceof ContainerModel) {
            ((ContainerModel) to).setChildren(new WidgetModel[0]);
        }
        to.enablePropertyChanged();
        copies.clear();
        return to;
    }

    /** Per widget class (copies have the class of their source): getter, setter, getter, setter, ... Built once. */
    private static final Hashtable ACCESSORS = new Hashtable();

    private static Method[] accessors(Class type) throws Exception {
        Method[] cached = (Method[]) ACCESSORS.get(type);
        if (cached != null) {
            return cached;
        }
        Vector found = new Vector();
        Method[] methods = type.getMethods();
        for (int i = 0; i < methods.length; i++) {
            Method getter = methods[i];
            String name = getter.getName();
            int prefix = name.startsWith("get_") ? 4 : name.startsWith("is_") ? 3 : 0;
            if (prefix == 0 || getter.getParameterTypes().length != 0 || name.equals("is_activated")) {
                continue;
            }
            try {
                Method setter = type.getMethod(new StringBuffer("set_").append(name.substring(prefix)).toString(),
                        new Class[] {getter.getReturnType()});
                found.addElement(getter);
                found.addElement(setter);
            } catch (NoSuchMethodException ignored) {
                // read-only property
            }
        }
        Method[] pairs = new Method[found.size()];
        found.copyInto(pairs);
        ACCESSORS.put(type, pairs);
        return pairs;
    }

    private void collect(WidgetModel from) throws Exception {
        WidgetModel to = (WidgetModel) from.getClass().newInstance();
        to.disablePropertyChanged();
        copies.put(from, to);
        if (from instanceof ContainerModel) {
            WidgetModel[] children = ((ContainerModel) from).getChildren();
            for (int i = 0; children != null && i < children.length; i++) {
                collect(children[i]);
            }
        }
    }

    private Object remap(Object value) {
        if (value instanceof WidgetModel) {
            // A reference out of the copied subtree (for example a popup elsewhere in the view) becomes null.
            return copies.get(value);
        }
        if (value instanceof WidgetModel[]) {
            WidgetModel[] old = (WidgetModel[]) value;
            Object array = Array.newInstance(value.getClass().getComponentType(), old.length);
            for (int i = 0; i < old.length; i++) {
                Array.set(array, i, old[i] == null ? null : copies.get(old[i]));
            }
            return array;
        }
        return value;
    }
}
