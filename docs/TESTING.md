# In-game test checklist

Deploy with `scripts/deploy.sh`, `/reload`, and turn on Lua errors (`/console scriptErrors 1` or BugSack).
Do this on the bank alt, with the AH addons you normally use enabled, except where a check says otherwise.

## The window
- [ ] Open the AH with every other AH addon disabled: no Lua errors, the window opens, and scan, post and cancel work.
- [ ] Drag it by the title bar, `/reload`, reopen the AH: it's where you left it. The X hides it until the next visit; `/fl show` or the **Show / Hide FirstListing** key brings it back. Closing the AH closes it.
- [ ] With Profiteer: after a `/reload`, the first AH open puts the window over Profiteer's, it's still in front 3 seconds later, and it can be clicked. Clicking Profiteer brings Profiteer forward. The X leaves Profiteer and the AH open; closing Profiteer closes both.
- [ ] With Profiteer, post and cancel from the window. **Check** a post that asks for confirmation: is Blizzard's prompt visible?
- [ ] With Profiteer, start its full scan, then a FirstListing scan. **Check:** do both finish? (If not, FirstListing has to wait for it.)
- [ ] Rows: every sellable item in your bags (no soulbound, quest or grey items), plus anything you have listed but no longer carry.
- [ ] Where Subassembly docks with Profiteer open (probably off screen: its own fix).

## The tab (needs Auctionator)
- [ ] Settings has **Show as an Auction House tab**, off. Without Auctionator the checkbox isn't there.
- [ ] Tick it: the window closes and a **FirstListing** tab sits after Auctionator's tabs. Clicking it shows the panel inside the AH; clicking Browse or an Auctionator tab hides it. Untick it: the window is back and the tab button is gone.
- [ ] Ticked, with Profiteer: the window is used while Profiteer is up. Its **Blizzard AH** button moves FirstListing to the tab; going back to Profiteer brings the window back. A typed price survives, and no scan starts.
- [ ] The Settings popup draws on top in the window and in the tab, also after a move.

## Prices
- [ ] An item with nothing listed: the tooltip names the addon the price came from.
- [ ] "of the Bear" gear with nothing listed doesn't suggest the plain item's price.

## Scan
- [ ] Opening the AH (or, with the tab option, selecting the tab) starts a scan by itself. Hide and show it within a minute: no second scan. The toolbar sits clear of the auctioneer portrait.
- [ ] **Scan** shows "Scanning n/N", then every row has a status. No row stays *not scanned* unless the AH dropped it.
- [ ] While it scans, click an item in Auctionator's Selling tab: both searches finish, nothing errors.
- [ ] An item you're in front on says *front* and Ahead 0. Have an alt post one at your price: rescan says *undercut* with Ahead 1 (a newer auction at the same price sorts first).
- [ ] An item with random suffixes (e.g. "of the Bear"): only that suffix's listings count.
- [ ] Close the AH mid-scan: no errors; reopen: rows are *not scanned*.

## Post and cancel
- [ ] **Post** on a commodity (ore, cloth): one auction of the quantity box at the Post at price, with the duration from Settings. **Check the duration labels: does index 3 really post 24h?** (Subassembly assumes 12/24/48.)
- [ ] **Post** on a non-stackable item (gear): it posts with buyout only, no bid.
- [ ] Post the last of an item (bags empty): the row stays on screen and turns *front*, without vanishing first.
- [ ] After a post the buttons go off once and come back once (no off-on-off-on), and the row shows *front* straight away (no second search: `/fl trace` shows no `SendSearchQuery` after the post) and its Post button greys out. Scan finds any undercut since.
- [ ] Undercut row with an auction listed: **Cancel (N)** cancels one per click (with the same sound as Auctionator's cancel) and counts down.
- [ ] Two of your auctions at one price with someone else's between them: the row says *front* and shows **Cancel (1)**, which cancels the one behind. If not, `/fl dump <name>` and send the output.
- [ ] During a scan, point at a Post button: the progress count stops moving; within a second Post is clickable and posts without "the Auction House is busy". Move away: the scan carries on.
- [ ] While a scan runs, the Post / Cancel / Post Next buttons stay greyed and "AH busy…" stays up steadily, with no flicker between searches.
- [ ] Bind **Post Next** (Keybindings > AddOns > FirstListing). The key posts the first undercut / not-listed row.
- [ ] Type a price into Post at (e.g. `1g 5s`): Post uses it; Scan replaces it.
- [ ] Bait: an item with 1–2 units from another seller far below the rest (have an alt post one at a third of the price) is red, says e.g. *not listed bait*, and the tooltip names the units, price and wall. Post Next skips it; Post still works; after posting, the row says *front bait* and Post greys out.
- [ ] An item whose Auctionator price was pumped but whose listings are back to normal is **not** flagged.
- [ ] **Hide** on a row you carry but don't sell: it leaves the list, and Scan / Post Next skip it. Tick **Show hidden**: it's back, greyed, status *hidden*, Post disabled; **Show** restores it. Right-click a row does the same. Still hidden after `/reload`.
- [ ] Settings: duration, items ahead allowed, bait % and bait units stick after `/reload`. An older install's suspicious % carries over as the bait %.

## Protected characters
- [ ] A scanned row's tooltip says who is **In front**. `/fl dump <name>` prints each listing's sellers, seller count and account flag: **check** the names are full names, and that commodities have them too.
- [ ] Settings > **Protected characters**: add a friend's full name; it survives `/reload`; Remove takes it off. Case doesn't matter.
- [ ] Friend in front, you not listed: *protected*, Post greyed, Post Next skips it. Type a price above theirs: Post works.
- [ ] Friend in front, you listed behind them: *protected*, no Cancel.
- [ ] A stranger in front of the friend: *not listed* or *undercut*, and Post takes the front.
- [ ] **Check:** an auction from another character on your own account shows *protected* without being on the list.
- [ ] With a name on the list, a full scan isn't noticeably slower (each item with no seller name waits half a second and searches once more).

## Mail
- [ ] At a mailbox, **Collect AH Mail** sits under the mail window at the right end of the Inbox / Send Mail tab row, clear of everything; it hides on the Send Mail tab. It takes gold from sales and items from expired/cancelled auctions; personal mail and COD letters stay.
- [ ] **Check:** `/dump AUCTION_EXPIRED_MAIL_SUBJECT, AUCTION_REMOVED_MAIL_SUBJECT, AUCTION_OUTBID_MAIL_SUBJECT` exist and match Forever's subjects.
- [ ] With nearly full bags: it stops taking items when they're full (and says so) but still takes the gold.

## Trace (finding what keeps the AH busy)
- [ ] With `/fl trace` on, post and cancel a few times: each post shows one `QueryOwnedAuctions` (from FirstListing or Subassembly, not both) and no search; each cancel shows one `QueryOwnedAuctions` and no search. Opening the AH shows one `QueryOwnedAuctions`.
- [ ] Same with Subassembly disabled: FirstListing still reads the owned list after each post and cancel (rows update, Cancel counts down).
- [ ] `/fl trace`, use the AH as usual for a few minutes (open it, browse, sell in Auctionator, Subassembly, FirstListing), then `/fl trace` again. It prints how busy the throttle was, how many requests were dropped, and requests per addon. `/reload` writes the full log to `WTF/Account/<account>/SavedVariables/FirstListing.lua` (`FirstListingDB.trace`).
