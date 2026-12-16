# FirstListing × Subassembly — design

Uses Subassembly's public API (`Subassembly.API.v1`, MINOR 1; contract in Subassembly's
`docs/API.md`) to tell FirstListing what an item cost to make, so the tab can say when a price
loses money, stop chasing an undercut below cost, and send restock work back to the crafter.

## Goals

1. **Loss flag:** a row whose suggested price is below break-even is flagged; Post Next skips it.
2. **Don't chase below cost:** undercut by a price below break-even → status `belowCost`, no
   Cancel.
3. **Margin column:** profit per unit at the suggested price.
4. **Restock and Craft Log:** a row's right-click menu adds the item to an account-wide
   Subassembly list, or opens Subassembly's Craft Log on it.

Subassembly is optional. Without it (or before its `READY`), FirstListing looks and behaves
exactly as it does today.

## API facts this relies on

- `GetItemCost(caller, item)` → `{ lastCrafted, avgCrafted, makeNow, buyNow, sellNow }`, each
  `{ each = copper, ... }` or nil. Rounded to whole copper.
- `GetBreakEven(caller, item, basis)` → the lowest listing price whose proceeds after the AH cut
  cover that basis's cost, in whole copper; nil when the basis has no cost. Deposit not included.
  Basis is `"lastCrafted" | "avgCrafted" | "makeNow" | "buyNow"`.
- The craft log is account-wide, so a bank alt gets `lastCrafted` and `avgCrafted` for items its
  other characters made. `makeNow` uses this character's recipes (plus alts' with "use alt
  recipes" on) and walks the recipe tree: it is the expensive one.
- Reads return nil until `IsReady()`; writes raise before then.
- Callbacks (CallbackHandler, `api.RegisterCallback(owner, event, fn)`): `READY`,
  `CRAFT_LOG_UPDATED(event, itemID|nil)`, `RECIPES_CHANGED`.
- `CanCraft(caller, item)` → usable recipes or nil.
- `AddToList(caller, item, target, listName)` → `listID, target` or `nil, "not_craftable" |
  "no_list"`. A new name creates the list. Nil target: a new item gets one craft's worth, an
  existing one keeps its target. Subassembly prints its own chat notice for the write.
- Plans are per character (unless "use alt recipes" shares them); lists are account-wide. That is
  why restock uses a list, not `AddPlan`.
- `ShowCraftLog(caller, item)` opens the Craft Log on the item.

## Costs.lua (new)

The only file that calls Subassembly. Loaded after `Rules.lua` in the TOC.

- `api = Subassembly and Subassembly.API and Subassembly.API.v1`, looked up at `PLAYER_LOGIN`
  (Subassembly loads first: `## OptionalDeps: Subassembly`). Caller name: `"FirstListing"`.
- `ns.Costs.Available()` → true when the API exists and `api.IsReady()`.
- `ns.Costs.For(itemKey)` → `{ cost, breakEven, basis }` or nil. Cached per itemID.
  - Battle pet keys (`battlePetSpeciesID ~= 0`) → nil.
  - Basis from `settings.costBasis`:
    - `"paid"` (default): try `avgCrafted`, then `lastCrafted`, then `makeNow`; first with a cost
      wins.
    - `"avgCrafted" | "lastCrafted" | "makeNow" | "buyNow"`: that one only.
  - One `GetItemCost` per lookup supplies `cost` (the chosen basis's `each`); `GetBreakEven` for
    the same basis supplies `breakEven`. FirstListing never redoes Subassembly's rounding.
  - `GetItemCost` computes `makeNow` even when the basis doesn't need it. Accepted: lookups are
    cached and happen per row, not per frame.
- `ns.Costs.CanRestock(itemKey)` → true when `CanCraft` returns a recipe. Cached per itemID.
- Cache invalidation, each followed by `ns.Changed()`:
  - `READY` → drop everything.
  - `CRAFT_LOG_UPDATED(itemID)` → drop that itemID; `nil` → drop everything.
  - `RECIPES_CHANGED` → drop `CanRestock`; drop costs only when the basis is `"paid"` or
    `"makeNow"` (those can reach `makeNow`).
  - Changing the cost basis setting → drop costs.
- `ns.Costs.AddToRestock(itemKey)` → `AddToList("FirstListing", itemID, nil,
  "FirstListing restock")`. On `nil, reason` print `"<item> can't be added to the restock list:
  no character you can use knows a recipe for it."` (`not_craftable`) or the raw reason
  otherwise. On success print nothing (Subassembly's notice confirms).
- `ns.Costs.ShowCraftLog(itemKey)` → `ShowCraftLog("FirstListing", itemID)`.
- Every API call is wrapped in `pcall`: a Subassembly error prints once per session and turns the
  integration off until `/reload`, never breaking the tab.

## Rules (pure, `Rules.lua`)

- `Rules.AH_CUT = 0.95` (Forever's 5% cut; Subassembly doesn't publish its own).
- `Rules.Margin(price, cost)` → `floor(price * AH_CUT) - cost`, or nil when either is nil.
- `Rules.IsLoss(price, breakEven)` → `price ~= nil and breakEven ~= nil and price < breakEven`.
- `Rules.Status(row, s)`: row gains `front` (the scan's front price) and `breakEven`. After the
  existing checks, a row that would be `undercut` or `notListed` returns **`belowCost`** when
  `Rules.IsLoss(row.front, row.breakEven)`. `front`, `notScanned` and `noPrice` are unchanged.
- `Rules.CancelTargets(owned, by, maxAhead, byAuction, belowCost)`: returns `{}` when
  `belowCost` is true. Cancelling would only lead to reposting at a loss.
- Loss flag: `row.loss = Rules.IsLoss(row.price, row.breakEven)`, where `row.price` is the
  suggested (possibly typed) price. A flag beside the status, like bait.
- `Rules.PickNext(rows)` also skips rows with `loss` or status `belowCost`.
- `Rules.CanPost` is unchanged: Post still works on loss and `belowCost` rows. Selling at a loss
  stays a deliberate click.

With no Subassembly, `breakEven` is nil, so `IsLoss` is false everywhere and every rule behaves as
before.

## UI

- **Margin column**, after the suggested price: profit per unit at the suggested price, green
  when ≥ 0, red when < 0, empty when there is no cost. Tooltip: cost, break-even, basis used
  ("avg crafted", "last crafted", "make now", "buy now"), "deposit not included". The column is
  hidden when `ns.Costs.Available()` is false.
- **Loss flag:** suggested price drawn orange with a "!". Recomputed as the price box changes.
  Distinct from bait's red row.
- **`belowCost` status:** orange text "below cost". Tooltip: "Front price 12g is below your
  break-even 15g (avg crafted). Matching it would lose money, so Cancel is off."
- **Right-click on a row** opens a menu instead of hiding at once. Use
  `MenuUtil.CreateContextMenu` if Forever's client has it (unverified: FirstListing uses no menu
  API yet; check in game first), else a small custom menu frame:
  - **Hide** / **Show** (same as the row's Hide button, which stays).
  - **Add to restock list**: shown when `ns.Costs.CanRestock(itemKey)`.
  - **Open in Craft Log**: shown when `ns.Costs.Available()`.
- **Settings:** a **Cost basis** choice: Paid (default), Average crafted, Last crafted, Make now,
  Buy now. Stored as `settings.costBasis` (`"paid"` default, merged by DEFAULTS; no migration).
  Shown only when Subassembly is installed.

## Files

- New: `Costs.lua`, `tests/test_costs.lua`.
- Changed: `FirstListing.toc` (`## OptionalDeps: Subassembly`, `Costs.lua` after `Rules.lua`),
  `Core.lua` (`costBasis` default), `Rules.lua`, `UI.lua` (column, colours, menu, setting),
  `Inventory.lua` (row assembly near `R.Status`: fill `front`, `breakEven`, `loss`, and pass
  `belowCost` to `CancelTargets`), `README.md`
  (Subassembly optional), `docs/TESTING.md`, the main design spec's "Living with Auctionator and
  Subassembly" section (pointer to this spec).

## Testing

- `tests/test_rules.lua`: `Margin` (rounding, nil inputs), `IsLoss` (equal is not a loss),
  `Status` → `belowCost` from both `undercut` and `notListed`, not from `front`; `CancelTargets`
  empty when `belowCost`; `PickNext` skips `loss` and `belowCost`; all unchanged with
  `breakEven = nil`.
- `tests/test_costs.lua` with a fake `Subassembly.API.v1`:
  - `"paid"` falls back avgCrafted → lastCrafted → makeNow; a single basis doesn't fall back.
  - API missing, or `IsReady()` false → `For` nil, `Available` false.
  - `CRAFT_LOG_UPDATED(id)` drops one entry; `nil` drops all; `RECIPES_CHANGED` drops costs only
    for `"paid"` / `"makeNow"`.
  - Battle pet keys → nil.
  - An API function that raises → integration off, one message printed.
  - `AddToRestock` passes `nil` target and the list name; `not_craftable` prints the message.
- `docs/TESTING.md` in game:
  - Crafted item listed: margin and tooltip basis match Subassembly's Craft Log.
  - Type a price below break-even → orange "!"; Post Next skips the row; Post still posts.
  - Undercut below break-even → "below cost", no Cancel.
  - Right-click menu with Subassembly loaded, and with it disabled (only Hide/Show).
  - On a bank alt: Add to restock list → Subassembly's chat notice; the crafter sees the item on
    "FirstListing restock".
  - Switch cost basis → margins change.

## Out of scope

Deposit in break-even, a restock target other than Subassembly's default, `AddPlan`, Subassembly's
`GetOpportunities`, per-suffix costs (Subassembly costs by itemID).
