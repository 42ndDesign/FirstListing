# FirstListing without a required AH addon: design

Date: 2026-12-27
Status: approved in conversation; revised after spec review; awaiting the user's review

Supersedes these parts of `2026-12-01-firstlisting-design.md`: the hard Auctionator dependency,
"Living with Auctionator and Subassembly" (placement), the docked-panel fallback, and price history
coming only from Auctionator. Everything else there still holds.

## Problem

FirstListing requires Auctionator and draws as a tab inside `AuctionHouseFrame`. Forever Profiteer
0.9.1 moves that frame to (100000, 100000) while its own window is open
(`UI/AHBridge.lua`), so FirstListing runs where nobody can see it. The frame stays shown, so
`ns.AHOpen()` is still true and scanning, posting and cancelling have what they need; only the
window's place is wrong.

## Goals

1. No AH addon is required. FirstListing works with Blizzard's AH alone, Auctionator, TSM,
   Countinghouse or Profiteer.
2. FirstListing has its own window, visible whatever another addon does with Blizzard's.
3. The AH tab stays as an option when LibAHTab is loaded.

## Not in scope

- Faster scanning. Batched summaries (`SearchForItemKeys`, browse) can't tell who is first at an
  equal price, which is the case FirstListing exists for. The scanner is unchanged.
- FirstListing keeping its own price history.
- Subassembly's docking, which likely has the same off-screen problem (its own repo).
- A resizable window; docking to other windows.

## Placement

The content (toolbar, rows, settings popup) is built once, as one frame. It is shown in one of two
hosts:

- **Window:** a frame on `UIParent` with a title bar and an X.
- **Tab holder:** an empty frame registered with LibAHTab. LibAHTab shows and hides the frame it is
  given, so it gets the holder, never the content itself.

### Which host

A pure function in `Rules.lua` decides:

`Rules.Host(tabWanted, tabAvailable, ahOnScreen)` returns `"tab"` when all three are true, else
`"window"`.

- `tabWanted`: the setting `useTab`, default **false**.
- `tabAvailable`: `LibStub("LibAHTab-1-0", true)` returns the library. It is looked up when the AH
  opens. FirstListing doesn't bundle LibAHTab.
- `ahOnScreen`: `Rules.OnScreen(left, right, top, bottom, screenW, screenH)`, with the frame's
  edges converted to UIParent's scale. False only when the frame is wholly outside the screen. When
  an edge is nil (layout not ready), the current host is kept, or the window when there is none yet,
  and it is looked at once more 0.1 s later.

This reads only where Blizzard's frame is. It uses no Profiteer setting or internal, so it also
covers other addons that move the frame the same way.

The host is worked out again:
- on `AUCTION_HOUSE_SHOW`, on the next frame;
- after any `SetPoint` on `AuctionHouseFrame` (`hooksecurefunc`), coalesced to the next frame;
- when `useTab` changes.

It is never worked out while the AH is closed: Profiteer puts Blizzard's frame back as the AH closes,
which fires the hook. The next `AUCTION_HOUSE_SHOW` decides.

### Moving between hosts

- **To the window** (Blizzard's frame went off screen, or the option was turned off): the content
  moves to the window and the window shows, unless the user closed it this visit.
- **To the tab** (Blizzard's frame came back, or the option was turned on): the content moves to the
  holder and the window hides. The tab isn't selected, since the user asked for Blizzard's window.
- The holder without its content shows one line: "FirstListing is in its own window."
- Typed prices, the scroll position and a running scan survive a move.
- A move never starts a scan. Today the content's `OnShow` calls `ns.AutoScan`, which would rescan
  after any move more than a minute after the last scan, and a rescan clears typed prices. So the
  automatic scan leaves the content's `OnShow` and is asked for only when the window opens (with the
  AH, by `/fl show` or by the binding) or the user selects the tab. `ns.AutoScan`'s own limits stay.

### Window behavior

- Named `FirstListingWindow`, 840 x 500, strata `HIGH` and toplevel, because Profiteer's main window
  is `HIGH`. Clamped to the screen.
- Opens when the AH opens and the host is the window. Opening it starts a scan, as selecting the tab
  does today.
- Dragged by its title bar. The position is saved in `FirstListingDB.window` (`point`, `rel`, `x`,
  `y`; account-wide). Without a saved position it opens centered.
- The X hides it for this AH visit. It leaves the AH, Profiteer and a running scan alone. The next
  visit opens it again.
- It isn't in `UISpecialFrames`: Esc closes the AH, and the window closes with it.
- `AUCTION_HOUSE_CLOSED` hides it. It can't be opened while the AH is closed.
- `/fl show` shows it, or selects the tab when the host is the tab.
- A new key binding, **Show / Hide FirstListing**, toggles the window; when the host is the tab, it
  selects the tab. It counts as closing or reopening the window for the current visit.

### The tab option

- Settings gets a checkbox, **Show as an Auction House tab**, visible only when LibAHTab is loaded.
  Its tooltip says the window is used while Blizzard's AH window is off screen.
- `useTab` is kept when LibAHTab isn't loaded, so the choice returns with the library.
- The tab is created the first time the host is the tab, once per session. LibAHTab can't remove a
  tab, so turning the option off hides its button. Tabs to its right may leave a gap until
  `/reload`. Turning it on again shows the same button.

## Prices

New file `Prices.lua`, loaded after `Rules.lua`. It is the only file that calls another addon for
prices. The Auctionator code in `Inventory.lua` moves here.

It supplies two things, which the row model uses as it uses Auctionator's today:

- `ns.HistPrice(key, itemKey, link)` returns `copper, sourceName`, or nil. It is the suggested price
  when nothing is listed.
- `ns.RefPrice(key, itemKey, link, current)` is the bait reference when a scan is too thin: the median of
  Auctionator's daily lows over its last 7 days, else `current`, else nil.

### Sources

Tried in this order for each item; the first positive price wins, so a source that errors or doesn't
know the item falls through to the next.

| Source | Available when | Price |
|---|---|---|
| Auctionator | `Auctionator.API.v1.GetAuctionPriceByItemLink` exists | by link, as today |
| TSM | `TSM_API.GetCustomPriceValue` exists | `("dbminbuyout", "i:" .. itemID)` |
| Countinghouse | `Countinghouse.GetPrice` exists | `(itemID)` |
| Profiteer | `ForeverProfiteer.Market.Current` exists | `(itemID, blackwater)` |

- Every availability check and call goes through `pcall`, and only a positive number is accepted.
- `blackwater` is `ForeverProfiteer.Scan.blackwater`, read with guards; nil means the faction AH.
- Profiteer's namespace is global for debugging, not a public API. If an update changes it, the
  source stops answering and nothing else breaks.
- Profiteer can stand in for Auctionator and for TSM (settings, off by default). It marks its tables
  `ForeverProfiteer = true`; a source whose global (`Auctionator` or `TSM_API`) has that mark is
  skipped. The stand-ins ignore suffixes and Blackwater, and Profiteer is asked directly anyway.
- There is no setting for the order.

### Suffixed gear and pets

A **variant** is an item whose item ID alone doesn't identify what is being sold: `itemSuffix` or
`battlePetSpeciesID` in its item key isn't 0, or its link's name differs from the base item's name
(`C_Item.GetItemNameByID` on the link and on the item ID, as Auctionator checks on Forever).

- TSM, Countinghouse and Profiteer are asked only for items known not to be variants. While either
  name isn't loaded, the item counts as a variant.
- Auctionator falls back to the base item's price when it has none for the suffix. For a variant its
  price is used only when both names are loaded and
  `Auctionator.API.v1.IsAuctionDataExactByItemLink(caller, link)` exists and returns true.
- Accepted gap: when Auctionator doesn't recognize a suffix, it files the item under its plain ID and
  calls that price exact, so a base-item price can still get through. It affects only the suggested
  price of an item with nothing listed.
- `RefPrice` doesn't use the plain item ID's history for a variant.
- One helper in `Prices.lua` answers "variant, not a variant, or not known yet" for both functions.

A variant with no usable price shows *no price* when nothing is listed, and the user types one.

### Caching

- Prices are cached per row key and cleared on `AUCTION_HOUSE_SHOW`, so each visit sees the newest.
- When the item isn't loaded yet, load it (`Item:CreateFromItemLink():ContinueOnItemLoad`), look once
  more and call `ns.Changed()`. Neither `HistPrice` nor `RefPrice` caches an answer (or a miss) while
  the item is loading or it isn't known whether it is a variant.

### With no source

- Rows with listings behave as today: the front price is suggested.
- Rows without listings show *no price* until the user types one.
- Bait is still judged from the listings. With `baitDepth` or fewer units from other sellers there is
  no reference, so nothing is flagged.

### Text

Tooltips and settings name the source that answered instead of always saying Auctionator: "Post at =
TSM's price (no listings)." The bait tooltip's reference reads "recent price". The settings help says
"a recent price from your price addon is used instead, if you have one."

## Files

- `FirstListing.toc`: `Dependencies: Auctionator` becomes `OptionalDeps: Auctionator,
  TradeSkillMaster, Countinghouse, ForeverProfiteer`; add `Prices.lua` and `Window.lua`.
- `Prices.lua` (new): sources, variants, caching.
- `Window.lua` (new): the window, the tab holder, choosing and changing the host, show and toggle.
  It loads after `UI.lua`.
- `UI.lua`: builds the content and refreshes it; the placement section moves out. Settings gains the
  tab checkbox.
- `Rules.lua`: `Host` and `OnScreen`.
- `Inventory.lua`: loses its Auctionator code; rows gain `histSource`.
- `Core.lua`: the `useTab` default, slash help, binding name.
- `Bindings.xml`: the show / hide binding.
- `README.md`, `docs/TESTING.md`: no required addon; the checks below.

`Scanner.lua`, `Actions.lua`, `Mail.lua` and `Trace.lua` don't change.

## Testing

Automated (`tests/`, same lupa harness, with fuller frame stubs where placement needs them):

- `Rules.Host`: every combination. `Rules.OnScreen`: on screen, partly off, parked at 100000, and a
  different scale.
- Placement: opens as a window with no LibAHTab; uses the tab when wanted, available and on screen;
  moves to the window when Blizzard's frame is parked and back when it returns; the X lasts for the
  visit and the next visit reopens; closing the AH hides the window; `/fl show` with the AH closed
  doesn't open it; moving hosts more than 60 s after the last scan doesn't start one and keeps typed
  prices; Blizzard's frame moving while the AH closes changes nothing; the saved position is restored.
- Prices: each source alone; order; a source that errors falls through; no source; both
  Profiteer stand-ins are skipped; ID-only sources are never asked about a variant; Auctionator's
  inexact price for a variant is refused; nothing is cached while loading; caches clear when the AH
  opens.
- Existing tests keep passing. Test files that load `Inventory.lua` also load `Prices.lua`, and the
  harness's `HookScript` must chain scripts rather than replace them.

In game (added to `docs/TESTING.md`):

- Blizzard's AH only, with every AH addon disabled: loads without errors, scans, posts, cancels.
- Profiteer: the window opens over Profiteer's and can be clicked; the X leaves Profiteer and the AH
  open; closing Profiteer closes both.
- Profiteer with the tab option and Auctionator on: "Blizzard AH" moves FirstListing to the tab, and
  going back to Profiteer brings the window back.
- The settings popup draws on top in both the window and the tab, also after a move.
- Post and cancel from the window while Blizzard's frame is off screen, including a post that asks
  for confirmation. **Unknown:** that prompt comes from Blizzard's sell frame and may not be visible.
- A FirstListing scan during a Profiteer full scan. **Unknown:** whether the searches disturb
  Profiteer's paging. If they do, a follow-up makes FirstListing wait.
- "of the Bear" gear with nothing listed doesn't suggest the base item's price.
