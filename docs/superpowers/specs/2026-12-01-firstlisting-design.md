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

**Bait.** Bait is a few of other sellers' units priced far below where their
supply really starts, put there to draw posts that the baiter buys out and
relists higher. The **wall** is the price of other sellers' (`baitDepth`+1)th
unit in the scan (setting, default 5; for gear, one unit per listing). Other
sellers' units below `baitPct` (setting, default 75%, i.e. 25% or more below) of the wall are bait. My
own units are never bait and don't count toward the wall. With `baitDepth`
units or fewer listed there's too little to judge by, and the wall is the
median of Auctionator's daily lows over its last 7 days of history (so one
pumped or crashed day doesn't move it), or Auctionator's current price
without history. With neither, nothing is bait. The current listings decide
whenever there are enough of them, so a price that was pumped and has fallen
back doesn't stay flagged.

Bait is a flag beside the status, not a status: the row is drawn in red with
*bait* after its status, its tooltip says how many units, at what price,
against what wall. Post Next skips it; Post is the operator's call (and greys
out once the row is *front*, as on any row). Later: a view to inspect the bait
and buy it out before posting.

**Status precedence** (the first that applies is shown):
*not scanned* → *no price* → *undercut* (the count is in the Ahead column) → *front* → *not listed*.

**Buyout only.** Items post with no bid, so nobody can hold one of my
auctions with a bid; commodities have no bids.

**Cancel targets** for a row = my cancellable owned auctions of that item
whose items ahead > `maxItemsAhead`. Items ahead is worked out per auction:
search rows carry the auction ID, so two of my auctions at one price with
someone between them are told apart (the front one stays, the one behind is a
target). An auction the scan didn't see by ID falls back to its price.

**Post Next pick** = the first row in display order whose status is
*undercut* or *not listed*, with bag stock and no bait. (Those statuses
already mean scanned and priced.)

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

Rows with bait are drawn in red.

Actions per row:
- **Post** — enabled when bag count ≥ 1, there is a price, not busy, and the
  row isn't already *front* (no need to post again).
  Posts `min(qty, bag count)` at the suggested price from the first bag slot
  holding the item. For a commodity that is one auction of that many; for an
  item, that many auctions of one. Works on rows with bait too.
- **Cancel (N)** — shown when there are cancel targets. Each click cancels one
  target. N counts down.

After an action, once the busy state clears, the owned list is read again
(unless another addon already asked for it since the action was sent: any
addon's request answers everyone, and the list counts as stale from the moment
a post or cancel is sent). The item isn't searched again: a post is assumed to
land in front of every auction at its price or higher in the last scan, and a
cancel drops that auction from it. The next Scan shows any undercut since. A
post or cancel that fails or gets no answer searches the item again. Posting
the last of an item keeps its row until the owned list has the new auction.

Global controls:
- **Scan** — reads the owned list, then searches every row in turn. Opening
  the tab starts a scan too, unless one is running or started less than a
  minute ago. Asking for more rows stops once every one of my auctions of the
  item has been seen (by auction ID), or other sellers' units already exceed
  `maxItemsAhead` with none of mine yet. A
  progress count shows while it runs.
- **Post Next** — posts the Post Next pick. Disabled while busy. Has a key
  binding (`BINDING_NAME_FIRSTLISTING_POSTNEXT`).
- **Settings:** duration (2h / 8h / 24h, stored as index 1/2/3, default 1: the
  whole approach is posting and cancelling often, so a long duration only
  ties the auction up),
  maxItemsAhead, baitPct, baitDepth.
- **Hide** (for items I carry but don't sell): a Hide button on each row, or
  right-click the row. Hidden items leave the list; Scan and Post Next skip
  them. A "Show hidden" toggle lists them (greyed, status *hidden*, no Post),
  each with a Show button to bring it back. Stored in `ignore[itemKey]`.

Scan and actions:
- A post or cancel during a scan pauses the scan queue until the busy state
  clears; then it resumes.
- `AUCTION_HOUSE_CLOSED` aborts the scan; rows it didn't reach stay *not
  scanned*.
- Bag changes (`BAG_UPDATE_DELAYED`) refresh bag counts and the row list
  without rescanning.

Avoiding "the Auction House is busy": posts and cancels need the click
itself, so they can't be queued for later. Instead:
- Pointing at Post, Cancel or Post Next holds the scan (no new searches; one
  already sent still finishes), so the AH's throttle is free when the click
  comes. Moving away resumes it; a hold lets go by itself after 5 s.
- While the throttle isn't free, Post, Cancel and Post Next are greyed out and
  the toolbar says "AH busy…"; they come back on
  `AUCTION_HOUSE_THROTTLED_SYSTEM_READY` (checked again every 0.25 s too).

No action ever cancels on its own, and nothing chains a cancel into a post.

## Mailbox

A **Collect AH Mail** button for the MailFrame inbox, under the mail window at
the right end of the Inbox / Send Mail tab row (the inbox's bottom row of
Prev / Open All / Next is full). For each inbox letter,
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
  - status precedence and bait (wall from listings, history fallback);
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
