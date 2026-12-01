# FirstListing — design

Date: 2026-12-01
Status: approved in conversation, pending written review

## Problem

On WoW Forever only the front listing of an item sells. Listings sort by unit
price, and at equal price the newest auction sorts first. The minimum deposit
is 1c, so the winning play is to keep one small auction (usually a stack of 1)
at the front, and post again whenever anyone gets ahead of you.

Auctionator can do each step, but across separate tabs. FirstListing is one
panel for a bank alt: what can I post, where do my auctions stand, and a
button for each action.

## Platform facts (verified in the installed Auctionator, build 357)

- Forever (Interface 16001) runs the **legacy AH API**: Auctionator's
  "Items Ahead" logic exists only in `Source_LegacyAH`.
- Search: `QueryAuctionItems(name, ..., exactMatch)` after
  `SortAuctionSetSort("list", "unitprice")`; gate on `CanSendAuctionQuery()`;
  results arrive via `AUCTION_ITEM_LIST_UPDATE`, read with
  `GetNumAuctionItems("list")` / `GetAuctionItemInfo("list", i)`. Pages hold
  50 results.
- Own auctions: `GetNumAuctionItems("owner")` / `GetAuctionItemInfo("owner", i)`.
- Post: `C_Container.PickupContainerItem(bag, slot)` →
  `ClickAuctionSellItemButton()` → `PostAuction(minBid, buyout, duration,
  stackSize, numStacks)`. Needs a hardware event. One call can post several
  stacks.
- Cancel: `CancelAuction(ownerIndex)`. Needs a hardware event. One auction
  per click. Not possible when the auction has a bid (`bidAmount > 0`) or has
  sold (`saleStatus == 1`).
- Durations on Forever: 2h / 8h / 24h (Auctionator `Source_Forever/Constants.lua`).
- Price history: `Auctionator.API.v1.GetAuctionPriceByItemLink(callerID, link)`.

## Rules

**Items ahead.** Walk the price-sorted search results for the item. For each
of my distinct unit prices, items ahead = total quantity of all results
listed before my first auction at that price. The server lists the newest
first among equal prices, so a newer auction at my price counts as ahead.
This is the same computation as Auctionator's
`UndercutScan.lua:ProcessScanResult`.

**Row items ahead** = items ahead of my best (front-most) auction.

**Undercut** = row items ahead > `maxItemsAhead` (setting, default 0).

**Front price** = unit price of the first result, mine or not.

**Suggested post price:**
1. Front price, if there are any results. Matching it puts the new auction in
   front, because the newest wins a tie.
2. Otherwise, Auctionator price history.
3. Otherwise blank: the row shows *no price*, and the user types a price.

The user can edit the price on any row. An edit holds until the next scan of
that item.

**Suspicious guard.** If the suggested price is below `suspiciousPct`
(setting, default 50%) of Auctionator's price, the row turns red and is
marked *suspicious*. Post Next skips it. The row's Post button still works.
With no Auctionator price, there is no guard.

**Bid = buyout.** Post with starting bid equal to buyout, so nobody can hold
an auction with a bid.

## AH panel

A frame docked to the right of the AuctionFrame. It shows when the AH opens
and hides when it closes.

Rows (one per item, keyed by clean item link so gear variants stay separate):
- every postable item in bags 0–5: not soulbound, not quest, not grey,
  not on the ignore list;
- every item I currently have listed, even with none left in bags.

Columns: icon + name, bag count, quantity box (number of stacks of 1;
default 1; remembered per item), my best price, items ahead, suggested price
(editable), status, actions.

Status: *front* · *undercut (N ahead)* · *not listed* · *no price* ·
*suspicious* · *not scanned*.

Actions per row:
- **Post** — when bag count ≥ 1 and there is a price. Posts `min(qty, bag
  count)` stacks of 1 at the suggested price. Then rescans the item.
- **Cancel** — on undercut rows. Each click cancels one of my auctions of that
  item that has items ahead, starting with the worst. It keeps my front
  auction if I have one, and skips auctions that can't be cancelled. The
  button shows how many are left, e.g. "Cancel (3)". Rescans the item when
  none are left.

Global controls:
- **Scan** — searches every row in turn with `CanSendAuctionQuery`
  throttling, showing a progress count. Pages through results only until it
  has found my front auction, or has seen enough to know items ahead is above
  the threshold.
- **Post Next** — posts the first row that is undercut or not listed, has
  stock and a price, and isn't suspicious. Binding: `BINDING_NAME_FIRSTLISTING_POSTNEXT`.
- **Settings**: duration (default 24h), maxItemsAhead, suspiciousPct.
- **Ignore**: right-click a row → hide it. A "show ignored" toggle lists them,
  so they can be un-ignored.

No action ever cancels on its own, and nothing chains a cancel into a post.

## Mailbox

A **Collect AH Mail** button on the MailFrame inbox. It takes money and items
only from auction house mail: sender is the auction house and subject is
sold / expired / cancelled / outbid. It takes them one letter at a time with
a short delay, and stops when bags are full or the mailbox closes. If Forever
needs a hardware event per take, the button becomes "Collect Next" (one
letter per click). This is checked in game during implementation.

## Saved variables

`FirstListingDB` (account-wide): `settings`, `ignore[itemKey]`,
`qty[itemKey]`. No price history of its own.

## Files

- `FirstListing.toc` — Interface 16001, `Dependencies: Auctionator`.
- `Core.lua` — namespace, saved vars, settings defaults.
- `Rules.lua` — pure functions: items ahead, status, suggested price, which
  auctions to cancel, Post Next selection. No WoW API calls.
- `Inventory.lua` — bag scan to postable items; owner auctions list.
- `Scanner.lua` — throttled per-item search queue over the legacy AH.
- `Actions.lua` — post, cancel and mail collect, each called from a click
  handler.
- `UI.lua` — panel, rows, buttons, binding.
- `Mail.lua` — mailbox button.
- `tests/` — lupa (Lua 5.1) runner with WoW stubs, like CrateShopper.

## Testing

- Unit tests for `Rules.lua`: items ahead with ties, newer auctions at equal
  price, my auctions at several prices, no results, only my results,
  suspicious threshold, cancel selection with bids, Post Next ordering.
- `Inventory.lua` / `Scanner.lua` against stubbed API results.
- In game on the bank alt: scan, post, cancel, Post Next binding, mail
  collect, and the full-bags stop.

## Out of scope (v1)

Buying, stock counts across characters, price charts, auto-cancel,
stack sizes other than 1, CurseForge publishing.

## Open questions to settle in game

- Does mail taking need a hardware event on Forever?
- Does `GetAuctionItemInfo` expose the owner name for every result? Same-faction
  alts show as "other sellers".
