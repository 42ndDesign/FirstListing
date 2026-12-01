# FirstListing — design

Date: 2026-12-01
Status: approved in conversation; revised after spec review

## Problem

On WoW Forever only the front listing of an item sells. Listings sort by unit
price, and at equal price the newest auction sorts first. The minimum deposit
is 1c, so the winning play is to keep one small auction (usually a stack of 1)
at the front, and post again whenever anyone gets ahead of you.

Auctionator can do each step, but across separate tabs. FirstListing is one
panel for a bank alt: what can I post, where do my auctions stand, and a
button for each action.

## Platform facts (verified in the installed Auctionator, build 357)

Forever (Interface 16001) runs the **legacy AH API**. Auctionator's
`Source_LegacyAH` is the working reference; the file names below are in it.

- **Search:** `SortAuctionSetSort("list", "unitprice")`, then
  `QueryAuctionItems(name, nil, nil, page, nil, nil, false, exactMatch)`,
  gated on `CanSendAuctionQuery()`. Results arrive via
  `AUCTION_ITEM_LIST_UPDATE` and are read with `GetNumAuctionItems("list")` /
  `GetAuctionItemInfo("list", i)` / `GetAuctionItemLink("list", i)`. Pages hold
  50 results. **Owner names can be nil on the first update:** a page counts as
  received only once every result's owner is filled in (`AH/Mixins/Scan.lua`
  `GotAllOwners`).
- **Own auctions:** `GetOwnerAuctionItems()` → `AUCTION_OWNED_LIST_UPDATE`,
  read with `GetNumAuctionItems("owner")` / `GetAuctionItemInfo("owner", i)`.
- **Post:** `ClearCursor()` → `ClickAuctionSellItemButton()` (clear the slot)
  → `C_Container.PickupContainerItem(bag, slot)` →
  `ClickAuctionSellItemButton()` → `ClearCursor()` → check
  `GetAuctionSellItemInfo()` → `PostAuction(minBid, buyout, runTime,
  stackSize, numStacks)` (`Tabs/Selling/Mixins/SaleItem.lua`).
  - `minBid` and `buyout` are **per stack**.
  - `runTime` is an **index** 1/2/3, which is 2h/8h/24h on Forever.
  - Needs a hardware event. One call can post several stacks.
- **Cancel:** `CancelAuction(ownerIndex)`. Needs a hardware event; one auction
  per click. Owner indexes shift after a cancel, so read the owner list again
  before each click (`AH/Wrappers.lua` `CancelAuction`). Not possible when
  the auction has a bid (`bidAmount > 0`) or has sold (`saleStatus == 1`).
- **Busy state** (`AH/Mixins/Throttling.lua`): after a post or cancel, no
  further queries or actions until the server confirms.
  - Post: `NEW_AUCTION_UPDATE` / `AUCTION_MULTISELL_UPDATE` /
    `AUCTION_MULTISELL_FAILURE`.
  - Cancel: `CHAT_MSG_SYSTEM` with `ERR_AUCTION_REMOVED`.
  - Also cleared by `UI_ERROR_MESSAGE`, or a 10 s timeout.
- **Price history:** `Auctionator.API.v1.GetAuctionPriceByItemLink(callerID,
  link)`. Returns nil when the item info isn't cached; load the item
  (`Item:CreateFromItemLink():ContinueOnItemLoad`) and try once more.

## Rules (pure functions in `Rules.lua`)

**Relevant results.** From the search results, keep only those whose clean
item link equals the row's key and whose unit price (buyout / quantity) is
> 0. That removes other suffix variants and bid-only auctions.

**Items ahead.** Walk the relevant results in server order. For each of my
distinct unit prices, items ahead = total quantity of the results before my
first auction at that price. The server lists the newest first among equal
prices, so a newer auction at my price counts as ahead. This is the same as
Auctionator's `Tabs/Cancelling/Mixins/UndercutScan.lua:ProcessScanResult`.

**Partial scans.** If the scan stopped paging before reaching my auction, that
price's items ahead is shown as "> N" (N = quantity seen) and counts as
undercut. Auctionator handles this case the same way.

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

**Bid = buyout.** Post with minBid equal to buyout, so nobody can hold an
auction with a bid.

**Cancel targets** for a row = my cancellable owner-list auctions of that item
at every unit price whose items ahead > `maxItemsAhead`. My front price is
never a target unless it is undercut too. Two of my auctions at the same
price can't be told apart, so matching is by price.

**Post Next pick** = the first row in display order that is undercut or not
listed, has bag stock and a price, and isn't suspicious.

## AH panel

A frame docked to the right of the AuctionFrame. It shows when the AH opens
and hides when it closes.

Rows (one per item, keyed by clean item link):
- every postable item in bags 0–5: not soulbound, not quest, not grey,
  not on the ignore list;
- every item I currently have listed (from the owner list), even with none
  left in bags.

Columns: icon + name, bag count, quantity box (number of stacks of 1;
default 1; remembered per item), my best price, items ahead, suggested price
(editable), status, actions.

Suspicious rows are drawn in red.

Actions per row:
- **Post** — enabled when bag count ≥ 1, there is a price, and not busy.
  Posts `min(qty, bag count)` stacks of 1 at the suggested price, from the
  first bag slot holding the item. Works on suspicious rows too.
- **Cancel (N)** — shown when there are cancel targets. Each click cancels one
  target, after reading the owner list again. N counts down.

After an action, once the busy state clears, the item is searched again and
the owner list refreshed.

Global controls:
- **Scan** — fetches the owner list, then searches every row in turn. A
  progress count shows while it runs. Paging stops as soon as my front-most
  auction has been seen, or items ahead already exceeds `maxItemsAhead` with
  none of mine yet.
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
- `Inventory.lua` — bag scan to postable items; owner-list snapshot.
- `Scanner.lua` — search queue: paging, owner wait, pause/abort.
- `Actions.lua` — post and cancel from click handlers; busy state.
- `UI.lua` — panel, rows, buttons.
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
- `Scanner.lua` and `Actions.lua` against stubbed API/events: owner-nil wait,
  pause while busy, abort on close, busy timeout.
- In game on the bank alt: scan, post, cancel,
  Post Next binding, mail collect, and the full-bags stop.

## Out of scope (v1)

Buying, stock counts across characters, price charts, auto-cancel,
stack sizes other than 1, CurseForge publishing.
