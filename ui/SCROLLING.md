# Scrolling settings pages (package `ui`, prototype)

Status: prototype on branch `ui-scroll`, host tests only. Nothing here has run on a unit yet.

## Research

Sources: the factory widget classes of the converted MU1161 `lsd.jar`, decompiled with CFR 0.152
(`WidgetList`, `AbstractTemplateList`, `AbstractListLUT`, `ListItem`, `Scrollbar`, `DefaultWidgetListController`,
`AbstractTemplateListController`, `AbstractViewHandler`, `AbstractWidget`), and the strings of the generated view
handler `Ssm_5458.jxe` (view `SMI_SETUP_MAIN`, skin1 `viewhandler.zip`). jxe2jar writes a broken class for
`Ssm_5458` (constant pool tag 0), so its code could not be decompiled; only its constant strings were read.

**Static children or a ListControl?** A factory `WidgetList` scrolls static children. `AbstractTemplateList.init`
registers every `ListItem` child once (`registerListItemChangedHandler`); the list counts the visible ones
(`updateListItems`). A `ListItem` without a `ListItemControl` counts as one item (`setListItemControl(null)` sets its
item count to 1, capped by its `limitation`; a limitation of 0 makes it count as none, so we set -1). A clone factory
is optional (`validateItemClones` runs only with one); without it the list draws the items themselves and sets their
x and y when it paints. No `ListControl`, ASL list or datapool is needed. Two limits follow:

- children set after the factory `View.init` are not registered, so every row slot must exist before it;
- a hidden `ListItem` leaves the list (and comes back when shown), so unused slots are hidden, not removed.

Our choice popup has used exactly this arrangement (a cloned drop-down `WidgetList`, static `ListItem`s, no clone
factory) on the unit since the first `ui` release; it only never had more items than fit.

**Touch.** `View.consumeTouchEvent` hit-tests the widget tree, so our cloned list gets touches like the factory one.
`AbstractTemplateListController` delays the press to the item by `forwardPressDelay` (120 ms, as our popup). A drag
goes to `DefaultWidgetListController.forwardTouchEventToListImplementation` (`DragCalculator.drag`, then `snap` on
release) when the list has a scroll range (`getMaximum() - getMinimum() > 0`) and `scrollTypeTouch` is not -1. A tap
goes to the item under the finger (`locationToIndex`), then to its button, whose `released` event is our action.

**Rotary knob.** HMI events reach `AbstractViewHandler.consumeEvent(HMIEvent)`, which calls `forwardInEvent`. The
generated view handler of the skin (`Ssm_5458`) overrides it and hands the event to its own widgets with
`consumeHMIEvent(event, "selectNext" | "selectPrevious" | "press" | "release" ...)`. Our clones are not in that code,
so **the knob never reaches them**. Inside a list everything else is factory: `AbstractTemplateListController`
moves the selection (`DefaultTemplateListSelectionStrategy`, first step focuses the first visible item),
`WidgetList.selectedIndexChanged` snaps the viewport so the focused item is in view, and press/release go to the focused
item as a tap. `AbstractWidget.consumeHMIEvent` requires the widget and all parents enabled, visible and available.

**Scroll bar.** `Ssm_5458` uses `de.vw.mib.widgets.Scrollbar` (its `init` signature with an `Adjustable`, widget name
`Scrollbar`), most likely bound to the setup list. A `Scrollbar` follows any `Adjustable` (`adjustableWidgetRef`):
it registers as the list's adjustment listener and sizes and moves its thumb (`imageScrollbarRef`) from the list's
range and value. Every `WidgetList` is an `Adjustable` (`TemplateListModel`). So a clone of it, bound to our list, is a
factory-looking position indicator. Its exact geometry and images are skin data that the host does not have.

## Approach

The rows of our page and of the extension page are static `ListItem`s in a `WidgetList` that is a **shallow clone of
the factory setup list** (`cloneNode`: its properties, so its separators, easing and look; no children, no list
control, no clone factory; run-time state not copied). Each item holds the cloned selector row, unchanged. This is
the arrangement our popup already runs on the unit, now with a scroll range. Why this and not the alternatives:

- adding rows to the factory setup list (its `TemplateListModel` and clone factory) would change a factory widget
  per row and run our code in every clone the factory makes while scrolling: more factory surface, more risk;
- a `ListControl` or ASL list needs datapool list ids we do not own;
- our own container with a manual offset would not have the factory scroll physics or look.

Details:

- Pitch 91 px as before (item height 91, spacing 0). Up to 6 rows (`FIT_ROWS`) the list is as tall as its rows and
  has no scroll range: the page looks and works as before, the note line under the last row. With more rows the list
  is 429 px tall (`SCROLL_HEIGHT`, the old row limit), the note line stays under it, and a clone of the factory scroll
  bar is shown at the factory x (only while the rows scroll; optional, a view without one still gets the page).
- Popup: up to 6 items as before; more items scroll in the same 6-item height, opened scrolled to the current one.
- Rotary: `SettingsPage.rotary(event)` hands an event to the open popup's list or to the rows list. Host tests prove
  focus moves through the rows and the focused row scrolls into view, and that press/release taps it. **Nothing calls it
  on the unit yet** (see Car test).
- Caps: 24 rows (`Page2.MAX_ROWS_2`), 16 popup items (`Page2.MAX_CHOICES_2`). Every slot is a deep clone of the
  factory selector (or drop-down item) made on the HMI thread inside the setup view's `init`, before `View.init`, and
  stays for the view's life. 24 rows are four times the old 6, about four screens, enough for a consent list of
  phones; more would lengthen `init` (see `ATTACH_MS` in the log) for little use. The extra slots are made only when an
  API 2 extension attaches; without one the page clones 6 rows and 6 popup items as before.
- Our own page: the four rows are in the new list; behaviour unchanged (host tests: same values, popups, saves).
  Since 2.2 (issue #12, row "Road name on AID") it has five rows: then the note line (hints, "Saved.", reasons) would
  not fit under them (5 x 91 + 20 + 100 > 549), so our own page scrolls in `SCROLL_HEIGHT` with the note under it.
  2.2.1 removed "Android Auto output" (four rows, no scrolling); the next RC adds "Time on AID" (five rows, scrolling).
  Extension pages keep the rule "scroll above 6 rows".
  `SettingsPage` takes up to 24 own rows and up to 16 choices per row now.

## Extension API 2

Additive, in the same package `com.pmcp.ui.ext` (see the javadoc of `MenuHost` and `Page2`):

- `MenuHost.API_2 = 2`; `MenuHost.API` stays 1. pmcp-ui accepts `apiVersion()` 1 or 2.
- With 2: `openPage` returns a `Page2` (cast it), `addRow` takes up to 24 rows, `setChoices` up to 16 items, and
  `Page2.reveal(Row)` scrolls a row into view without moving the rotary focus.
- An API 1 extension keeps 6 rows and 6 items (more are refused or cut, as before), even though the page object is
  the same. The build compiles the WL test stub against the frozen API 1 interfaces (`ui/test/api1`) and runs the
  tests with that class file.
- If the extra slots cannot be made (any `Throwable`), the API 2 extension stays on the API 1 limits (6 rows, 6 choices;
  `addRow` returns null beyond them) and this is logged; our page is unchanged.

## Car test (not provable on the host)

The host runs the real widget classes but has no renderer, touch screen, knob, skin data or display manager.

1. Look: our page with 4 rows looks exactly as before (pitch, separators, no scroll bar). A WL page with 12 rows:
   separators between rows, scroll bar at the right place and size, partial fifth row, note line under the list.
2. Touch: drag scrolls stepless with snap; a tap after a drag does not trigger a row; a short tap still opens a row
   (120 ms press delay, as the popup); the popup with more than 6 items scrolls.
3. `ATTACH_MS` in `pmcp-ui.log` with the WL API 2 extension installed (24 + 16 slots) against without.
4. Rotary: today the knob does not reach our page at all. Check what it does while our page is open: the factory
   handler probably still moves the focus of the factory setup list under our page, and a knob press might trigger a
   factory entry under it (an old risk, not new here). Making the knob work needs a sixth guarded hook at the start of
   `AbstractViewHandler.consumeEvent(HMIEvent)` that hands rotation (`HMIEvent.TYPE_ROTATION`) and the knob press to
   `SettingsPage.rotary` while the page is shown. The event ids, direction and press event type of the knob are
   unknown: log them on the unit first. That hook touches every view's event path: supervisor review before a card.

## Open risks

- `cloneNode` copies every property of the factory setup list; a value that differs on the unit (scroll type,
  easing) could make the list feel different from the factory list. Scroll types are forced to the popup's values.
- The scroll bar donor is found by type (bound to the setup list, else the only one). If the skin binds it otherwise
  or its thumb image is outside its subtree, the clone shows no thumb.
- The page and popup rotary focus are factory-managed: in rotary mode a list always focuses an item.
