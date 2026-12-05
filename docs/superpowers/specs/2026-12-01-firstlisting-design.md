# FirstListing — design

Date: 2026-12-01
Status: approved in conversation; revised after spec review; revised
2026-12-05 for the modern AH and an AH tab

## Problem

On WoW Forever only the front listing of an item sells. Listings sort by unit
price, and at equal price the newest auction sorts first. The minimum deposit
is 1c, so the winning play is to keep one small auction (usually a stack of 1)
at the front, and post again whenever anyone gets ahead of you.

Auctionator can do each step, but across separate tabs. FirstListing is one
AH tab for a bank alt: what can I post, where do my auctions stand, and a
button for each action.

## Platform facts

Forever (Interface 16001) runs the **modern AH** (`AuctionHouseFrame`,
`C_AuctionHouse`). Revised 2026-12-05: the first draft assumed the legacy AH
from reading Auctionator's code; Subassembly uses the modern API in game.
Auctionator's `Source_ModernAH` is the working reference; the file names
below are in it.

- **Item keys:** `C_AuctionHouse.GetItemKeyFromItem(location)`; rows are keyed
  by `itemID suffix level petSpecies` (`Utilities/ItemKeyString.lua`).
  `C_AuctionHouse.GetItemKeyInfo(itemKey)` gives the name and `isCommodity`;
  it can be nil until `ITEM_KEY_ITEM_INFO_RECEIVED`.
- **Search:** `C_AuctionHouse.SendSearchQuery(itemKey, sorts, true)`
  (`true` splits my own auctions into their own rows). Sort by price for
  commodities, by buyout for items. Results arrive via
  `COMMODITY_SEARCH_RESULTS_UPDATED(itemID)` /
  `ITEM_SEARCH_RESULTS_UPDATED(itemKey)`; read with
  `GetNumCommoditySearchResults` / `GetCommoditySearchResultInfo` (fields
  `unitPrice`, `quantity`, `numOwnerItems`, `containsOwnerItem`) or
  `GetNumItemSearchResults` / `GetItemSearchResultInfo` (`buyoutAmount`,
  `quantity`, `owners`, `containsOwnerItem`, `itemKey`). More rows:
  `RequestMoreCommoditySearchResults` / `RequestMoreItemSearchResults`, until
  `HasFull...SearchResults`. The server sometimes drops a search or answers
  with nothing; send it again (`AH/Mixins/SearchScan.lua`).
- **Throttle:** `C_AuctionHouse.IsThrottledMessageSystemReady()` before every
  query (`AH/Mixins/Throttling.lua`). Auctionator shares the same throttle.
- **Own auctions:** `C_AuctionHouse.QueryOwnedAuctions(sorts)` →
  `OWNED_AUCTIONS_UPDATED`; `GetNumOwnedAuctions()` /
  `GetOwnedAuctionInfo(i)` (`auctionID`, `itemKey`, `itemLink`, `status`
  (1 = sold), `quantity`, `buyoutAmount` per unit, `bidder`).
- **Post:** commodities `C_AuctionHouse.PostCommodity(location, duration,
  quantity, unitPrice)`: one auction of `quantity`. Items
  `C_AuctionHouse.PostItem(location, duration, quantity, nil, buyout)`: no
  bid, buyout only. Duration is an index 1/2/3, which is 2h/8h/24h on Forever
  (`Source_Forever/Constants.lua`). Needs a hardware event. If either call
  returns true the client wants a confirmation: hand the post to Blizzard's
  sell frame (`CachePendingPost`), as Auctionator does.
- **Cancel:** `C_AuctionHouse.CancelAuction(auctionID)`. Needs a hardware
  event; one auction per click. Not possible on a sold auction or one with a
  bidder.
- **Busy state:** after a post or cancel, no further queries or actions until
  the server confirms: `AUCTION_HOUSE_AUCTION_CREATED` /
  `AUCTION_MULTISELL_UPDATE` (last one) / `AUCTION_MULTISELL_FAILURE` for a
  post, `AUCTION_CANCELED` for a cancel. Also cleared by `UI_ERROR_MESSAGE`,
  or a 10 s timeout.
- **Price history:** `Auctionator.API.v1.GetAuctionPriceByItemLink(callerID,
  link)`. Returns nil when the item info isn't cached; load the item
  (`Item:CreateFromItemLink():ContinueOnItemLoad`) and try once more.
- **Secret values:** Forever hides some values from addons (item counts,
  tooltip text). Read them through `issecretvalue`, as Subassembly's
  `ns.plain` does; a secret value counts as unknown.

## Living with Auctionator and Subassembly

- Most users run Auctionator, which adds Shopping, Selling, Cancelling and
  Auctionator tabs to the bottom of the AH through **LibAHTab** (it ships the
  library, so FirstListing gets it from `LibStub`). FirstListing registers its
  own tab the same way and draws inside `AuctionHouseFrame`, using the same
  content area as Auctionator's tabs. If LibAHTab isn't there, FirstListing
  falls back to a panel docked right of the AH.
- Subassembly docks its planner to the right of the AH. A tab never competes
  with it for screen space. (Revisit: if the tab feels wrong in game, the
  alternative is a panel docked right of Subassembly's.)
- Search results are global events that every addon sees. FirstListing acts
  only on results for the search it sent, waits on the shared throttle, sends
  a search again when the server drops it, and after 8 s without an answer
  leaves that row *not scanned* and moves on.

## Rules (pure functions in `Rules.lua`)

**Relevant results.** Search rows become `{unit, quantity, mine}`, where
`mine` is how many of the row's units are mine. Items: keep only rows whose
item key equals the row's key and whose buyout is > 0 (that removes other
suffixes and bid-only auctions); unit price = buyout. Commodities: unit price
= `unitPrice`; `mine` = `numOwnerItems`, or the whole row when the row says it
contains mine but gives no count.

**Items ahead.** Walk the relevant results in server order. For each of my
distinct unit prices, items ahead = the number of *other sellers'* units
listed before my first row at that price, plus other sellers' units in that
same row. The server lists the newest first among equal prices, and a
commodity row can mix my units with others' at one price, so others at my
price count as ahead. My own cheaper auctions don't count: they aren't
competition. This follows Auctionator's
`Tabs/Cancelling/Mixins/UndercutScan.lua:ProcessSearchResults`.

**Partial scans.** If the scan stopped asking for more rows before reaching
one of my prices, that price's items ahead is shown as "> N" (N = other
sellers' units seen) and counts as undercut.

**Row items ahead** = items ahead of my best (front-most) price.

**Undercut** = row items ahead > `maxItemsAhead` (setting, default 0).

**Front price** = unit price of the first relevant result, mine or not.

**Suggested post price:**
1. Front price, if there are any relevant results. Matching it puts the new
   auction in front, because the newest wins a tie.
2. Otherwise, Auctionator price history.
3. Otherwise blank.

The user can edit the price on any row. An edit holds until the next scan of
that item.

**Suspicious guard.** If the suggested price is below `suspiciousPct`
(setting, default 50%) of Auctionator's price, the row is suspicious. With no
Auctionator price, there is no guard.

**Status precedence** (the first that applies is shown):
*not scanned* → *suspicious* → *no price* → *undercut (N ahead)* → *front* →
*not listed*.

**Buyout only.** Items post with no bid, so nobody can hold one of my
auctions with a bid; commodities have no bids.

**Cancel targets** for a row = my cancellable owned auctions of that item at
every unit price whose items ahead > `maxItemsAhead`. My front price is never
a target unless it is undercut too. Matching is by price; cancelling is by
auction ID.

**Post Next pick** = the first row in display order whose status is
*undercut* or *not listed*, with bag stock. (Those statuses already mean
scanned, priced and not suspicious.)

**Display order:** by item name.

## AH tab

A **FirstListing** tab at the bottom of the AH (see above).

Rows (one per item key):
- every postable item in my bags: not soulbound, not quest, not grey,
  `C_AuctionHouse.IsSellItemValid`, not on the ignore list;
- every item I currently have listed (from the owned list), even with none
  left in bags.

Columns: icon + name, bag count, quantity box (default 1; remembered per
item), my best price, items ahead, suggested price (editable), status,
actions.

Suspicious rows are drawn in red.

Actions per row:
- **Post** — enabled when bag count ≥ 1, there is a price, and not busy.
  Posts `min(qty, bag count)` at the suggested price from the first bag slot
  holding the item. For a commodity that is one auction of that many; for an
  item, that many auctions of one. Works on suspicious rows too.
- **Cancel (N)** — shown when there are cancel targets. Each click cancels one
  target. N counts down.

After an action, once the busy state clears, the owned list is read again and
the item searched again.

Global controls:
- **Scan** — reads the owned list, then searches every row in turn. A
  progress count shows while it runs. Asking for more rows stops as soon as
  my front-most auction has been seen, or items ahead already exceeds
  `maxItemsAhead` with none of mine yet.
- **Post Next** — posts the Post Next pick. Disabled while busy. Has a key
  binding (`BINDING_NAME_FIRSTLISTING_POSTNEXT`).
- **Settings:** duration (2h / 8h / 24h, stored as index 1/2/3, default 3),
  maxItemsAhead, suspiciousPct.
- **Ignore:** right-click a row → hide it. A "show ignored" toggle lists them,
  so they can be un-ignored.

Scan and actions:
- A post or cancel during a scan pauses the scan queue until the busy state
  clears; then it resumes.
- `AUCTION_HOUSE_CLOSED` aborts the scan; rows it didn't reach stay *not
  scanned*.
- Bag changes (`BAG_UPDATE_DELAYED`) refresh bag counts and the row list
  without rescanning.

No action ever cancels on its own, and nothing chains a cancel into a post.

## Mailbox

A **Collect AH Mail** button on the MailFrame inbox. For each inbox letter,
`GetInboxInvoiceInfo(i)` tells whether it's auction mail ("seller" = sale
proceeds, "buyer" = won item). Expired, cancelled and outbid mail has no
invoice; it is matched by turning the client's own global format strings
(`AUCTION_EXPIRED_MAIL_SUBJECT`, `AUCTION_REMOVED_MAIL_SUBJECT`,
`AUCTION_OUTBID_MAIL_SUBJECT`) into patterns and testing the subject. That
works in any client language. In game, check that these globals exist on
Forever and match its subjects. Inbox indexes shift after a take, so it
walks from the bottom up.

Taking mail needs no hardware event on Forever: Subassembly
(`~/projects/Subassembly/Mail.lua` `ns.TakeFromMail`) takes attachments in a
`C_Timer` loop and works in game. FirstListing uses the same pattern:
- one click on the button runs the whole loop;
- each pass rescans the inbox, because indexes shift as emptied letters
  disappear;
- `TakeInboxMoney` / `TakeInboxItem` take one thing per step, then poll until
  it has left the letter (0.2 s polls, up to 10). The server errors if rushed.
- 0.5 s gap between takes;
- stops when free bag slots reach 0 (items only; money is still taken) or
  the mailbox closes (`MAIL_CLOSED`).

## Saved variables

`FirstListingDB` (account-wide): `settings`, `ignore[itemKey]`,
`qty[itemKey]`. No price history of its own.

## Files

- `FirstListing.toc` — Interface 16001, `Dependencies: Auctionator`,
  `SavedVariables: FirstListingDB`.
- `Bindings.xml` — Post Next binding.
- `Core.lua` — namespace, saved vars, settings defaults.
- `Rules.lua` — pure functions: relevant results, items ahead, status,
  suggested price, cancel targets, Post Next pick. No WoW API calls.
- `Inventory.lua` — bag scan to postable items; owned-list snapshot.
- `Scanner.lua` — search queue: throttle, retries, paging, pause/abort.
- `Actions.lua` — post and cancel from click handlers; busy state.
- `UI.lua` — AH tab (LibAHTab, docked-panel fallback), rows, buttons.
- `Mail.lua` — mailbox button.
- `tests/` — lupa (Lua 5.1) runner with WoW stubs, like CrateShopper.

## Testing

- Unit tests for `Rules.lua`:
  - items ahead with ties and newer auctions at equal price;
  - my auctions at several prices;
  - no results, only my results;
  - partial scans;
  - the zero-buyout and suffix filters;
  - status precedence and the suspicious threshold;
  - cancel targets with bids;
  - Post Next ordering.
- `Scanner.lua` and `Actions.lua` against stubbed API/events: foreign
  results ignored, dropped searches retried, paging and its stop rule, pause
  while busy, abort on close, busy timeout.
- In game on the bank alt: scan, post, cancel,
  Post Next binding, mail collect, and the full-bags stop.

## Out of scope (v1)

Buying, a docked panel beside Subassembly (unless the tab doesn't work
out), stock counts across characters, price charts, auto-cancel,
CurseForge publishing.
