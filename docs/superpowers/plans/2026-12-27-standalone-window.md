# Standalone Window Implementation Plan

> **For agentic workers:** REQUIRED: Use superpowers-extended-cc:subagent-driven-development (if subagents available) or superpowers-extended-cc:executing-plans to implement this plan. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** FirstListing runs with no required AH addon, in its own window, with the AH tab as an option.

**Architecture:** `Prices.lua` becomes the only file that asks other addons for prices. `UI.lua` builds the content once; `Window.lua` puts it in a window or in a LibAHTab holder, from where Blizzard's AH frame actually is. Scanner, Actions, Mail and Trace don't change.

**Tech Stack:** WoW Forever addon (Lua 5.1, Interface 16001); tests in Python with lupa.

**Spec:** `docs/superpowers/specs/2026-12-27-standalone-window-design.md`

All code below was run in a scratch copy: after Task 1 and after Task 2 the tests and the syntax check pass. Nothing was run in game.

Work on the branch `standalone-window`. Diffs are against the state the previous task leaves; apply them as edits or with `patch -p1`. Commit messages carry no attribution lines.

---

### Task 1: Price sources

**Goal:** Prices come from whichever price addon is installed, and Auctionator is no longer required.

**Files:**
- Create: `Prices.lua`
- Create: `tests/test_prices.lua`
- Modify: `Inventory.lua` (Auctionator code moves out; rows gain `histSource`)
- Modify: `UI.lua` (text names the source)
- Modify: `FirstListing.toc`
- Modify: `tests/harness.lua`
- Modify: `tests/test_mail.lua`
- Modify: `tests/test_scanner.lua`

**Acceptance Criteria:**
- [ ] Auctionator, TSM, Countinghouse and Profiteer each work alone, in that order; errors fall through
- [ ] A suffixed item never gets a base-item price from an ID-only source or an inexact Auctionator price
- [ ] Nothing is cached until the item is loaded; caches clear on `AUCTION_HOUSE_SHOW`
- [ ] The toc has no `Dependencies` line

**Verify:** `uv run --with lupa python3 tests/run.py` and `uv run --with lupa python3 tests/syntax.py` → 0 failed, `syntax ok`

**Steps:**

- [ ] **Step 1: Write the tests**

Create `tests/test_prices.lua`:

````lua
-- Prices.lua against fake price addons.
local ORE = { itemID = 2770, itemSuffix = 0, itemLevel = 0, battlePetSpeciesID = 0 }
local SWORD = { itemID = 900, itemSuffix = 0, itemLevel = 20, battlePetSpeciesID = 0 }
local ORE_LINK, BEAR_LINK = "|Hitem:2770|h[Copper Ore]|h", "|Hitem:900:7|h[Sword of the Bear]|h"

local function setup(globals)
  local names = { [2770] = "Copper Ore", [ORE_LINK] = "Copper Ore", [900] = "Sword", [BEAR_LINK] = "Sword of the Bear" }
  local waiting = {}
  local function item() return { ContinueOnItemLoad = function(_, fn) waiting[#waiting + 1] = fn end } end
  local api = {
    C_Item = { GetItemNameByID = function(v) return names[v] end },
    Item = { CreateFromItemLink = item, CreateFromItemID = item },
  }
  for k, v in pairs(globals or {}) do api[k] = v end
  return load_addon({ "Core.lua", "Rules.lua", "Prices.lua" }, api), names, waiting
end

local function auctionator(price, exact, lows)
  return {
    API = { v1 = {
      GetAuctionPriceByItemLink = function() return price end,
      IsAuctionDataExactByItemLink = function() return exact end,
    } },
    Database = { GetPriceHistory = function(_, key)
      return (key == "2770" or key == "900") and lows or {}
    end },
  }
end
local function tsm(price, asked)
  return { GetCustomPriceValue = function(what, id)
    if asked then asked[#asked + 1] = what .. " " .. id end
    return price
  end }
end
local function profiteer(price, asked)
  return { Scan = { blackwater = true }, Market = { Current = function(id, blackwater)
    if asked then asked[#asked + 1] = { id, blackwater } end
    return price, 5, 60, "Your scan", false
  end } }
end

local function check(ns, price, source)
  local p, s = ns.HistPrice("k", ORE, ORE_LINK)
  eq(p, price); eq(s, source)
end

test("prices: no price addon, no price and no error", function()
  local ns = setup()
  check(ns, nil, nil)
  eq(ns.RefPrice("k", ORE, ORE_LINK, nil), nil)
end)

test("prices: each source answers alone", function()
  local asked = {}
  check(setup({ Auctionator = auctionator(100, true) }), 100, "Auctionator")
  check(setup({ TSM_API = tsm(101, asked) }), 101, "TSM")
  eq(asked[1], "dbminbuyout i:2770")
  check(setup({ Countinghouse = { GetPrice = function(id) return id == 2770 and 102 end } }), 102, "Countinghouse")
  asked = {}
  check(setup({ ForeverProfiteer = profiteer(103, asked) }), 103, "Profiteer")
  eq(asked[1][1], 2770); eq(asked[1][2], true, "the Blackwater AH's price there")
end)

test("prices: the first source with a price wins; errors and misses fall through", function()
  check(setup({ Auctionator = auctionator(100, true), TSM_API = tsm(101) }), 100, "Auctionator")
  check(setup({ Auctionator = auctionator(nil, false), TSM_API = tsm(0),
    Countinghouse = { GetPrice = function() error("changed") end }, ForeverProfiteer = profiteer(103) }), 103, "Profiteer")
  check(setup({ ForeverProfiteer = {} }), nil, nil)
end)

test("prices: Profiteer posing as Auctionator or TSM is skipped", function()
  local a, t = auctionator(1, true), tsm(2)
  a.ForeverProfiteer, t.ForeverProfiteer = true, true
  check(setup({ Auctionator = a, TSM_API = t, ForeverProfiteer = profiteer(103) }), 103, "Profiteer")
end)

test("prices: a suffixed item never gets the base item's price", function()
  local asked = {}
  local ns = setup({ Auctionator = auctionator(100, false), TSM_API = tsm(101, asked), ForeverProfiteer = profiteer(103, asked) })
  eq(ns.HistPrice("k", SWORD, BEAR_LINK), nil)
  eq(#asked, 0, "sources that only know the base item aren't asked")
  ns = setup({ Auctionator = auctionator(100, true) })
  eq(ns.HistPrice("k", SWORD, BEAR_LINK), 100, "Auctionator has this suffix's price")
end)

test("prices: a suffixed item isn't judged by the base item's history", function()
  local ns = setup({ Auctionator = auctionator(100, true, { { minSeen = 10 } }) })
  eq(ns.RefPrice("k", SWORD, BEAR_LINK, 100), 100)
  eq(ns.RefPrice("o", ORE, ORE_LINK, 100), 10)
end)

test("prices: nothing is looked up or remembered until the item is loaded", function()
  local ns, names, waiting = setup({ Auctionator = auctionator(100, true, { { minSeen = 90 } }) })
  names[2770] = nil
  check(ns, nil, nil)
  check(ns, nil, nil)
  eq(ns.RefPrice("k", ORE, ORE_LINK, 7), 7)
  eq(#waiting, 2, "asked once for the link and once for the base item")
  local redraws = 0
  ns.On("FL_CHANGED", function() redraws = redraws + 1 end)
  names[2770] = "Copper Ore"
  for _, fn in ipairs(waiting) do fn() end
  advance(0.1)
  eq(redraws, 1)
  check(ns, 100, "Auctionator")
  eq(ns.RefPrice("k", ORE, ORE_LINK, 7), 90)
end)

test("prices: kept for the visit, looked up again on the next", function()
  local ns = setup({ Auctionator = auctionator(100, true) })
  check(ns, 100, "Auctionator")
  _G.Auctionator = auctionator(200, true)
  check(ns, 100, "Auctionator")
  fire("AUCTION_HOUSE_SHOW")
  check(ns, 200, "Auctionator")
end)
````

`tests/harness.lua`:

````diff
--- a/tests/harness.lua
+++ b/tests/harness.lua
@@ -95,7 +95,9 @@
   _G.FirstListingDB = nil
   _G.C_AuctionHouse = nil
   _G.AuctionHouseFrame = nil
-  _G.Auctionator = nil
+  for _, name in ipairs({ "Auctionator", "TSM_API", "Countinghouse", "ForeverProfiteer", "LibStub", "C_Item", "Item" }) do
+    _G[name] = nil
+  end
   _G.C_AddOns = nil
   for k, v in pairs(api or {}) do _G[k] = v end
   local ns = {}
````

`tests/test_mail.lua`:

````diff
--- a/tests/test_mail.lua
+++ b/tests/test_mail.lua
@@ -1,4 +1,4 @@
-local ns = load_addon({ "Core.lua", "Rules.lua", "Inventory.lua", "Mail.lua" })
+local ns = load_addon({ "Core.lua", "Rules.lua", "Prices.lua", "Inventory.lua", "Mail.lua" })
 local M = ns.Mail
 
 local G = {
@@ -47,7 +47,7 @@
     C_Container = { GetContainerNumFreeSlots = function(bag) return bag == 0 and free.n or 0 end },
   }
   for k, v in pairs(G) do api[k] = v end
-  local ns = load_addon({ "Core.lua", "Rules.lua", "Inventory.lua", "Mail.lua" }, api)
+  local ns = load_addon({ "Core.lua", "Rules.lua", "Prices.lua", "Inventory.lua", "Mail.lua" }, api)
   fire("ADDON_LOADED", "FirstListing")
   fire("MAIL_SHOW")
   return ns
````

`tests/test_scanner.lua`:

````diff
--- a/tests/test_scanner.lua
+++ b/tests/test_scanner.lua
@@ -1,5 +1,5 @@
 -- Scanner and Actions against a stubbed C_AuctionHouse.
-local FILES = { "Core.lua", "Rules.lua", "Inventory.lua", "Scanner.lua", "Actions.lua" }
+local FILES = { "Core.lua", "Rules.lua", "Prices.lua", "Inventory.lua", "Scanner.lua", "Actions.lua" }
 
 local ORE = { itemID = 2770, itemSuffix = 0, itemLevel = 0, battlePetSpeciesID = 0 }
 local SWORD = { itemID = 900, itemSuffix = 7, itemLevel = 20, battlePetSpeciesID = 0 }
@@ -59,6 +59,7 @@
   local ns = load_addon(FILES, {
     C_AuctionHouse = AH,
     AuctionHouseFrame = ahFrame,
+    C_Item = { GetItemNameByID = function() return "Copper Ore" end },
     ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end },
     C_Container = {
       GetContainerNumSlots = function(bag) return bag == 0 and #(bagItems or {}) or 0 end,
````

- [ ] **Step 2: Run them and see them fail**

Run: `uv run --with lupa python3 tests/run.py`
Expected: an error that `Prices.lua` can't be opened.

- [ ] **Step 3: Write `Prices.lua` and use it**

Create `Prices.lua`:

````lua
-- What an item goes for according to whichever price addon is installed. The only file that asks
-- another addon for prices; none of them is required. Two answers: HistPrice (the suggested price
-- when nothing is listed) and RefPrice (the bait reference when a scan is too thin). No frames here.
local _, ns = ...

local CALLER = "FirstListing"

-- Profiteer can pose as Auctionator or TSM. Its stand-ins ignore suffixes and Blackwater, and it
-- is asked directly below, so they are skipped.
local function standIn(t) return type(t) == "table" and t.ForeverProfiteer == true end

-- Tried in order; the first positive price wins. Every call runs under pcall, so a source that
-- isn't installed (or whose internals changed) just doesn't answer. idOnly: the source knows only
-- the base item, so it's never asked about a variant.
local SOURCES = {
  { name = "Auctionator", price = function(_, link, variant)
    if standIn(Auctionator) then return nil end
    local api = Auctionator.API.v1
    -- without a price for the suffix, Auctionator answers with the base item's
    if variant and not api.IsAuctionDataExactByItemLink(CALLER, link) then return nil end
    return api.GetAuctionPriceByItemLink(CALLER, link)
  end },
  { name = "TSM", idOnly = true, price = function(itemID)
    if standIn(TSM_API) then return nil end
    return TSM_API.GetCustomPriceValue("dbminbuyout", "i:" .. itemID)
  end },
  { name = "Countinghouse", idOnly = true, price = function(itemID)
    return Countinghouse.GetPrice(itemID)
  end },
  -- Profiteer's namespace is global for debugging, not a public API: an update may change it
  { name = "Profiteer", idOnly = true, price = function(itemID)
    local scan = ForeverProfiteer.Scan
    return (ForeverProfiteer.Market.Current(itemID, scan and scan.blackwater))
  end },
}

local prices, refs, loading = {}, {}, {} -- by row key, for this AH visit

-- Whether the item ID alone doesn't say what is being sold (a suffix, a pet), and whether both
-- names are loaded. Until they are, nothing is looked up: Auctionator would answer for the base item.
local function identify(itemKey, link)
  local nameOf = C_Item and C_Item.GetItemNameByID
  if not (nameOf and link) then return nil, false end
  local name, base = ns.plain(nameOf(link)), ns.plain(nameOf(itemKey.itemID))
  if not name or not base or name == "" or base == "" then return nil, false end
  return (itemKey.itemSuffix or 0) ~= 0 or (itemKey.battlePetSpeciesID or 0) ~= 0 or name ~= base, true
end

-- Asks for the item's names once per visit; the redraw looks the price up again.
local function load(key, itemKey, link)
  if loading[key] or not (link and Item and Item.CreateFromItemLink and Item.CreateFromItemID) then return end
  loading[key] = true
  Item:CreateFromItemLink(link):ContinueOnItemLoad(ns.Changed)
  Item:CreateFromItemID(itemKey.itemID):ContinueOnItemLoad(ns.Changed)
end

-- copper, source name; nil when no source has a price for exactly this item.
function ns.HistPrice(key, itemKey, link)
  local c = prices[key]
  if c then return c.price, c.source end
  local variant, loaded = identify(itemKey, link)
  if not loaded then
    load(key, itemKey, link)
    return nil
  end
  c = {}
  for _, s in ipairs(SOURCES) do
    if not (s.idOnly and variant) then
      local ok, p = pcall(s.price, itemKey.itemID, link, variant)
      p = ok and ns.plain(p)
      if type(p) == "number" and p > 0 then
        c.price, c.source = math.floor(p + 0.5), s.name
        break
      end
    end
  end
  prices[key] = c
  return c.price, c.source
end

-- The reference price for bait when a scan is too thin to judge by: the median of Auctionator's
-- daily lows over its last 7 days of history, so one pumped (or crashed) day doesn't move it.
-- Without that history (or for a variant: the history is the base item's), the current price.
-- Auctionator's history isn't in its public API, so the call is guarded.
local REF_DAYS = 7
function ns.RefPrice(key, itemKey, link, current)
  if refs[key] ~= nil then return refs[key] or current end
  local variant, loaded = identify(itemKey, link)
  if not loaded then return current end
  local lows = {}
  if not variant then
    local id = itemKey.itemID
    local keys = { tostring(id) }
    if (itemKey.itemLevel or 0) > 0 then table.insert(keys, 1, "g:" .. id .. ":" .. itemKey.itemLevel) end
    for _, dbKey in ipairs(keys) do
      local ok, hist = pcall(function() return Auctionator.Database:GetPriceHistory(dbKey) end)
      if ok and type(hist) == "table" and #hist > 0 then
        for i = 1, math.min(REF_DAYS, #hist) do -- newest first
          local low = tonumber(hist[i].minSeen)
          if low and low > 0 then lows[#lows + 1] = low end
        end
        break
      end
    end
  end
  refs[key] = ns.Rules.Median(lows) or false
  return refs[key] or current
end

ns.On("AUCTION_HOUSE_SHOW", function() prices, refs, loading = {}, {}, {} end)
````

`Inventory.lua`:

````diff
--- a/Inventory.lua
+++ b/Inventory.lua
@@ -1,4 +1,4 @@
--- What can be posted (bags), what is listed (the owned-auctions list), Auctionator's price,
+-- What can be posted (bags), what is listed (the owned-auctions list),
 -- and the row model the tab draws: one row per item key. No frames here.
 local _, ns = ...
 local R = ns.Rules
@@ -162,60 +162,6 @@
   return true
 end
 
--- ---------------------------------------------------------------------------------------------
--- Auctionator's price (per key; loads the item once if it isn't cached yet)
--- ---------------------------------------------------------------------------------------------
-local hist, loading = {}, {}
-function ns.HistPrice(key, link)
-  if hist[key] ~= nil then return hist[key] or nil end
-  local api = Auctionator and Auctionator.API and Auctionator.API.v1
-  if not (api and api.GetAuctionPriceByItemLink and link) then return nil end
-  local ok, price = pcall(api.GetAuctionPriceByItemLink, "FirstListing", link)
-  if ok and price then
-    hist[key] = price
-    return price
-  end
-  if not loading[key] and Item and Item.CreateFromItemLink then
-    loading[key] = true
-    local item = Item:CreateFromItemLink(link)
-    item:ContinueOnItemLoad(function()
-      local ok2, p = pcall(api.GetAuctionPriceByItemLink, "FirstListing", link)
-      hist[key] = (ok2 and p) or false
-      ns.Changed()
-    end)
-  end
-  return nil
-end
-
--- The reference price for bait when a scan is too thin to judge by: the median of
--- Auctionator's daily lows over its last 7 days of history, so one pumped (or crashed) day
--- doesn't move it. Falls back to Auctionator's current price. Auctionator's history isn't in
--- its public API, so every step is guarded.
-local REF_DAYS = 7
-local refs = {}
-function ns.RefPrice(key, itemKey, h)
-  if refs[key] ~= nil then return refs[key] or h end
-  local db = Auctionator and Auctionator.Database
-  local lows = {}
-  if db and db.GetPriceHistory and itemKey then
-    local id = itemKey.itemID
-    local keys = { tostring(id) }
-    if (itemKey.itemLevel or 0) > 0 then table.insert(keys, 1, "g:" .. id .. ":" .. itemKey.itemLevel) end
-    for _, dbKey in ipairs(keys) do
-      local ok, hist = pcall(db.GetPriceHistory, db, dbKey)
-      if ok and type(hist) == "table" and #hist > 0 then
-        for i = 1, math.min(REF_DAYS, #hist) do -- newest first
-          local low = tonumber(hist[i].minSeen)
-          if low and low > 0 then lows[#lows + 1] = low end
-        end
-        break
-      end
-    end
-  end
-  refs[key] = ns.Rules.Median(lows) or false
-  return refs[key] or h
-end
-
 -- Name and icon for a row (bags first, then the owned link, then the AH's item key info).
 local function describe(key, itemKey, link, icon)
   local name
@@ -252,13 +198,13 @@
     if not ignored or s.showIgnored then
       local owned, prices = ns.OwnedFor(key)
       local scan = ns.scans[key]
-      local h = ns.HistPrice(key, k.link)
+      local h, histSource = ns.HistPrice(key, k.itemKey, k.link)
       local name, icon = describe(key, k.itemKey, k.link, k.icon)
       local row = {
         key = key, itemKey = k.itemKey, link = k.link, name = name, icon = icon, ignored = ignored,
         bags = bags[key] and bags[key].count or 0,
         qty = (ns.db and ns.db.qty[key]) or 1,
-        hist = h, listed = #owned > 0, scanned = scan ~= nil,
+        hist = h, histSource = histSource, listed = #owned > 0, scanned = scan ~= nil,
       }
       local by, byAuction = {}, {}
       if scan then
@@ -271,7 +217,7 @@
         row.myBest = best
       end
       if ns.priceEdit[key] then row.price, row.priceSource = ns.priceEdit[key], "edit" end
-      if scan then row.bait = R.Bait(scan.results, ns.RefPrice(key, k.itemKey, h), s.baitPct, s.baitDepth) end
+      if scan then row.bait = R.Bait(scan.results, ns.RefPrice(key, k.itemKey, k.link, h), s.baitPct, s.baitDepth) end
       row.status = R.Status(row, s)
       row.targets = scan and R.CancelTargets(owned, by, s.maxItemsAhead, byAuction) or {}
       rows[#rows + 1] = row
@@ -322,5 +268,5 @@
   if not found then ns.Print("no row matches \"" .. filter .. "\".") end
 end
 
-ns.On("AUCTION_HOUSE_SHOW", function() ns.keep, refs = {}, {} end)
+ns.On("AUCTION_HOUSE_SHOW", function() ns.keep = {} end)
 ns.On("BAG_UPDATE_DELAYED", function() if ns.AHOpen() then ns.Changed() end end)
````

`UI.lua`:

````diff
--- a/UI.lua
+++ b/UI.lua
@@ -85,13 +85,13 @@
   GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
   if r.link then GameTooltip:SetHyperlink(r.link) else GameTooltip:SetText(r.name) end
   GameTooltip:AddLine(" ")
-  if r.hist then GameTooltip:AddDoubleLine("Auctionator price", ns.Money(r.hist), 1, 1, 1, 1, 1, 1) end
+  if r.hist then GameTooltip:AddDoubleLine(r.histSource .. " price", ns.Money(r.hist), 1, 1, 1, 1, 1, 1) end
   if r.priceSource == "front" then GameTooltip:AddLine("Post at = the front price.", 0.7, 0.7, 0.7)
-  elseif r.priceSource == "history" then GameTooltip:AddLine("Post at = Auctionator's price (no listings).", 0.7, 0.7, 0.7)
+  elseif r.priceSource == "history" then GameTooltip:AddLine("Post at = " .. r.histSource .. "'s price (no listings).", 0.7, 0.7, 0.7)
   elseif r.priceSource == "edit" then GameTooltip:AddLine("Post at = your price, until the next scan.", 0.7, 0.7, 0.7) end
   if r.bait then
     local b = r.bait
-    local where = b.source == "listings" and "where other sellers' supply starts" or "Auctionator's recent price"
+    local where = b.source == "listings" and "where other sellers' supply starts" or "recent price"
     GameTooltip:AddLine(("Bait: %d from other sellers at %s, below %d%% of %s (%s). Post Next skips this row."):format(
       b.units, ns.Money(b.front), ns.settings.baitPct, ns.Money(b.wall), where), 1, 0.3, 0.3, true)
   end
@@ -318,7 +318,7 @@
       .. "is drawn in red and Post Next skips it.")
   p.depth = numberRow(-118, "Bait: up to (units)", "baitDepth",
     "Supply starts past this many of other sellers' units; fewer cheap units than this can be bait. "
-      .. "With this many or fewer listed, Auctionator's 7-day median low is used instead.")
+      .. "With this many or fewer listed, a recent price from your price addon is used instead, if you have one.")
 
   local close = button(p, "Close", 60, 20)
   close:SetPoint("BOTTOMRIGHT", -10, 10)
````

`FirstListing.toc`:

````diff
--- a/FirstListing.toc
+++ b/FirstListing.toc
@@ -3,12 +3,13 @@
 ## Notes: Keep the front listing on the Auction House: see where your auctions stand, post, cancel and collect AH mail from one tab.
 ## Author: 42nd Design
 ## Version: @project-version@
-## Dependencies: Auctionator
+## OptionalDeps: Auctionator, TradeSkillMaster, Countinghouse, ForeverProfiteer
 ## SavedVariables: FirstListingDB
 ## X-License: MIT
 
 Core.lua
 Rules.lua
+Prices.lua
 Inventory.lua
 Scanner.lua
 Actions.lua
````

- [ ] **Step 4: Verify and commit**

Run: `uv run --with lupa python3 tests/run.py` and `uv run --with lupa python3 tests/syntax.py`
Expected: `83 passed, 0 failed` and `syntax ok`

```bash
git add Prices.lua Inventory.lua UI.lua FirstListing.toc tests
git commit -m "Prices from any price addon; Auctionator is optional"
```


### Task 2: Window and optional tab

**Goal:** FirstListing opens in its own window, or in an AH tab when that is wanted and possible.

**Files:**
- Create: `Window.lua`
- Create: `tests/test_window.lua`
- Modify: `Rules.lua` (`OnScreen`, `Host`)
- Modify: `UI.lua` (builds the content; placement moves out; tab checkbox)
- Modify: `Core.lua` (`useTab`, slash help, binding name)
- Modify: `Bindings.xml`
- Modify: `FirstListing.toc`
- Modify: `tests/harness.lua` (frame stub with parents and visibility)
- Modify: `tests/test_rules.lua`

**Acceptance Criteria:**
- [ ] The window opens with the AH and closes with it; the X lasts for the visit
- [ ] The tab is used only when `useTab` is on, LibAHTab is loaded and Blizzard's frame is on screen
- [ ] Moving between hosts never starts a scan and keeps typed prices
- [ ] The dragged position is saved and restored
- [ ] LibAHTab is given the holder, never the content

**Verify:** `uv run --with lupa python3 tests/run.py` and `uv run --with lupa python3 tests/syntax.py` → 0 failed, `syntax ok`

**Steps:**

- [ ] **Step 1: Write the tests**

Create `tests/test_window.lua`:

````lua
-- Window.lua (with the real UI.lua) against a fake AH frame and a fake LibAHTab.
local FILES = { "Core.lua", "Rules.lua", "Prices.lua", "Inventory.lua", "Scanner.lua", "Actions.lua", "UI.lua", "Window.lua" }

-- opts: lib (LibAHTab is loaded), useTab, window (saved position)
local function setup(opts)
  opts = opts or {}
  local st = { left = 16, scans = 0, printed = {} }
  local ah = newFrame()
  ah.shown = false
  function ah:GetLeft() return st.left end
  function ah:GetRight() return st.left and st.left + 800 end
  function ah:GetTop() return st.left and 900 end
  function ah:GetBottom() return st.left and 400 end
  function ah:GetEffectiveScale() return 1 end
  local AH = {
    IsThrottledMessageSystemReady = function() return true end,
    QueryOwnedAuctions = function() end,
    GetNumOwnedAuctions = function() return 0 end,
  }
  local tabs = {}
  local lib = {
    CreateTab = function(_, id, frame) st.created = (st.created or 0) + 1; tabs[id] = { button = newFrame(), frame = frame }; frame:Hide() end,
    GetButton = function(_, id) return tabs[id].button end,
    SetSelected = function(_, id) tabs[id].frame:Hide(); tabs[id].frame:Show() end,
  }
  local ns = load_addon(FILES, {
    AuctionHouseFrame = ah, C_AuctionHouse = AH,
    LibStub = opts.lib and function(name) return name == "LibAHTab-1-0" and lib or nil end or nil,
  })
  function UIParent:GetWidth() return 1920 end
  function UIParent:GetHeight() return 1080 end
  function UIParent:GetEffectiveScale() return 1 end
  _G.FirstListingDB = { version = 4, settings = { useTab = opts.useTab }, window = opts.window }
  fire("ADDON_LOADED", "FirstListing")
  ns.Print = function(m) st.printed[#st.printed + 1] = m end
  local scan = ns.AutoScan
  ns.AutoScan = function() local ran = scan(); if ran then st.scans = st.scans + 1 end return ran end
  st.tab = tabs
  function st.open() ah.shown = true; fire("AUCTION_HOUSE_SHOW"); advance(2) end
  function st.close() fire("AUCTION_HOUSE_CLOSED"); ah.shown = false; advance(2) end
  function st.move(left) st.left = left; ah:SetPoint("TOPLEFT"); advance(0.2) end
  return ns, st, ah
end
local function win() return FirstListingWindow end
local function content() return FirstListingFrame end

test("window: with no AH addon it opens with the AH, scans once and closes with it", function()
  local ns, st = setup()
  st.open()
  truthy(content():IsVisible()); eq(content():GetParent(), win())
  eq(st.scans, 1)
  st.close()
  eq(win():IsShown(), false)
  ns.Show()
  eq(win():IsShown(), false); eq(#st.printed, 1)
end)

test("window: used although Blizzard's window is parked off screen", function()
  local ns, st = setup({ lib = true, useTab = true })
  st.left = 100000
  st.open()
  truthy(content():IsVisible()); eq(content():GetParent(), win()); eq(st.scans, 1)
  eq(st.created, nil, "no tab was needed yet")
end)

test("window: LibAHTab alone doesn't bring the tab; the option is off by default", function()
  local ns, st = setup({ lib = true })
  st.open()
  eq(content():GetParent(), win()); eq(st.created, nil)
end)

test("window: the X lasts for this visit", function()
  local ns, st = setup()
  st.open()
  win().close.scripts.OnClick()
  eq(win():IsShown(), false)
  st.move(100000)
  eq(win():IsShown(), false, "Blizzard's window moving doesn't reopen it")
  st.close(); st.open()
  truthy(win():IsShown(), "next visit")
end)

test("window: the binding toggles it", function()
  local ns, st = setup()
  st.open()
  FirstListing_Toggle(); eq(win():IsShown(), false)
  FirstListing_Toggle(); eq(win():IsShown(), true)
end)

test("window: the position is saved after a drag and restored", function()
  local ns, st = setup()
  st.open()
  win():ClearAllPoints(); win():SetPoint("TOPLEFT", UIParent, "TOPLEFT", 50, -60)
  win().bar.scripts.OnDragStop()
  local saved = FirstListingDB.window
  eq(saved.x, 50); eq(saved.y, -60)
  ns, st = setup({ window = saved })
  st.open()
  local point, _, rel, x, y = win():GetPoint()
  eq(point, "TOPLEFT"); eq(rel, "TOPLEFT"); eq(x, 50); eq(y, -60)
end)

test("tab: used when wanted; selecting it scans", function()
  local ns, st = setup({ lib = true, useTab = true })
  st.open()
  local t = st.tab.FirstListing
  eq(content():GetParent(), t.frame); eq(content():IsVisible(), false); eq(st.scans, 0)
  ns.Show(); advance(1)
  truthy(content():IsVisible()); eq(st.scans, 1)
end)

test("tab: wanted but LibAHTab isn't loaded: the window, and the choice is kept", function()
  local ns, st = setup({ useTab = true })
  st.open()
  eq(content():GetParent(), win()); eq(FirstListingDB.settings.useTab, true)
end)

test("tab: another addon parks Blizzard's window and brings it back; no new scan", function()
  local ns, st = setup({ lib = true, useTab = true })
  st.open(); ns.Show(); advance(120)
  ns.priceEdit.x = 5
  eq(st.scans, 1)
  st.move(100000); advance(2)
  eq(content():GetParent(), win()); truthy(content():IsVisible())
  truthy(st.tab.FirstListing.frame.note:IsShown())
  advance(120)
  st.move(16); advance(2)
  eq(content():GetParent(), st.tab.FirstListing.frame); eq(win():IsShown(), false)
  eq(st.tab.FirstListing.frame.note:IsShown(), false)
  eq(st.scans, 1); eq(ns.priceEdit.x, 5); eq(st.created, 1)
end)

test("tab: parked in the first moment of the visit still opens and scans", function()
  local ns, st, ah = setup({ lib = true, useTab = true })
  ah.shown = true; fire("AUCTION_HOUSE_SHOW"); advance(0.05)
  eq(content():GetParent(), st.tab.FirstListing.frame)
  st.move(100000); advance(2)
  truthy(content():IsVisible()); eq(st.scans, 1)
end)

test("tab: the option switches at once and hides the tab's button", function()
  local ns, st = setup({ lib = true, useTab = true })
  st.open()
  ns.settings.useTab = false; ns.PlaceContent()
  truthy(content():IsVisible()); eq(content():GetParent(), win())
  eq(st.tab.FirstListing.button:IsShown(), false)
  ns.settings.useTab = true; ns.PlaceContent()
  eq(content():GetParent(), st.tab.FirstListing.frame)
  truthy(st.tab.FirstListing.button:IsShown()); eq(st.created, 1)
end)

test("window: Blizzard's window going back as the AH closes changes nothing", function()
  local ns, st, ah = setup({ lib = true, useTab = true })
  st.left = 100000
  st.open()
  fire("AUCTION_HOUSE_CLOSED")
  st.move(16)
  eq(content():GetParent(), win()); eq(win():IsShown(), false)
end)

test("window: Blizzard's layout not ready: the window, then another look", function()
  local ns, st, ah = setup({ lib = true, useTab = true })
  st.left = nil
  ah.shown = true; fire("AUCTION_HOUSE_SHOW"); advance(0.05)
  eq(content():GetParent(), win())
  st.left = 16; advance(0.2)
  eq(content():GetParent(), st.tab.FirstListing.frame)
end)

test("window: a slow first open still scans", function()
  local ns, st, ah = setup()
  local late = 0
  _G.GetTime = function() return now() + late end
  ah.shown = true; fire("AUCTION_HOUSE_SHOW")
  late = 1.5
  advance(2)
  truthy(content():IsVisible()); eq(st.scans, 1)
end)
````

`tests/harness.lua`:

````diff
--- a/tests/harness.lua
+++ b/tests/harness.lua
@@ -46,19 +46,69 @@
 end
 
 -- ---------------------------------------------------------------------------------------------
--- A frame stub good enough for event registration and the scripts Core.lua uses.
+-- A frame stub: events, scripts (HookScript chains), parents, visibility (OnShow / OnHide fire when
+-- a frame really appears or disappears, through its parents too) and points. Any other Capitalized
+-- method exists and does nothing.
 -- ---------------------------------------------------------------------------------------------
 local eventFrames = {}
-local function frameStub()
-  local f = { scripts = {}, events = {}, shown = true }
+local function noop() end
+local stubMeta = { __index = function(_, k) if type(k) == "string" and k:find("^%u") then return noop end end }
+
+function newFrame(parent)
+  local f = setmetatable({ scripts = {}, events = {}, children = {}, points = {}, shown = true }, stubMeta)
+  local function visible(x)
+    while x do
+      if not x.shown then return false end
+      x = x.parent
+    end
+    return true
+  end
+  local function tree(x, out)
+    out[#out + 1] = { x, visible(x) }
+    for _, c in ipairs(x.children) do tree(c, out) end
+    return out
+  end
+  local function change(fn)
+    local before = tree(f, {})
+    fn()
+    for _, e in ipairs(before) do
+      local x, was = e[1], e[2]
+      local is = visible(x)
+      local s = is ~= was and x.scripts[is and "OnShow" or "OnHide"]
+      if s then s(x) end
+    end
+  end
   function f:RegisterEvent(e) self.events[e] = true end
   function f:UnregisterEvent(e) self.events[e] = nil end
   function f:UnregisterAllEvents() self.events = {} end
   function f:SetScript(k, fn) self.scripts[k] = fn end
-  function f:HookScript(k, fn) self.scripts[k] = fn end
-  function f:Show() self.shown = true end
-  function f:Hide() self.shown = false end
+  function f:HookScript(k, fn)
+    local old = self.scripts[k]
+    self.scripts[k] = old and function(...) old(...); fn(...) end or fn
+  end
+  function f:Show() change(function() self.shown = true end) end
+  function f:Hide() change(function() self.shown = false end) end
+  function f:SetShown(on) if on then self:Show() else self:Hide() end end
   function f:IsShown() return self.shown end
+  function f:IsVisible() return visible(self) end
+  function f:GetParent() return self.parent end
+  function f:SetParent(p)
+    change(function()
+      if self.parent then
+        for i, c in ipairs(self.parent.children) do
+          if c == self then table.remove(self.parent.children, i) break end
+        end
+      end
+      self.parent = p
+      if p then p.children[#p.children + 1] = self end
+    end)
+  end
+  function f:ClearAllPoints() self.points = {} end
+  function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
+  function f:GetPoint() return unpack(self.points[1] or {}, 1, 5) end
+  function f:CreateFontString() return newFrame(self) end
+  function f:CreateTexture() return newFrame(self) end
+  if parent then f:SetParent(parent) end
   eventFrames[#eventFrames + 1] = f
   return f
 end
@@ -79,7 +129,12 @@
   }
   _G.GetTime = function() return clock end
   _G.time = function() return math.floor(clock) end
-  _G.CreateFrame = function() return frameStub() end
+  _G.CreateFrame = function(_, name, parent)
+    local f = newFrame(parent)
+    if name then _G[name] = f end
+    return f
+  end
+  _G.UIParent = newFrame()
   _G.print = _G.print
   _G.issecretvalue = nil
   _G.InCombatLockdown = function() return false end
````

`tests/test_rules.lua`:

````diff
--- a/tests/test_rules.lua
+++ b/tests/test_rules.lua
@@ -252,3 +252,22 @@
   -- none of mine yet and others already beyond max: all of mine are undercut anyway
   eq(R.ShouldStopPaging({ resA(90, 1, 0, 9) }, 100, 0, owned), true)
 end)
+
+test("on screen: any part counts; parked far away or not laid out doesn't", function()
+  local on = ns.Rules.OnScreen
+  eq(on(16, 800, 900, 400, 1920, 1080), true)
+  eq(on(-700, 100, 900, 400, 1920, 1080), true, "partly off")
+  eq(on(100000, 100800, 101080, 100500, 1920, 1080), false, "parked")
+  eq(on(-900, -100, 900, 400, 1920, 1080), false, "off the left edge")
+  eq(on(nil, nil, nil, nil, 1920, 1080), nil, "no layout yet")
+end)
+
+test("host: the tab only when wanted, available and on screen", function()
+  for _, w in ipairs({ true, false }) do
+    for _, a in ipairs({ true, false }) do
+      for _, o in ipairs({ true, false }) do
+        eq(ns.Rules.Host(w, a, o), (w and a and o) and "tab" or "window")
+      end
+    end
+  end
+end)
````

- [ ] **Step 2: Run them and see them fail**

Run: `uv run --with lupa python3 tests/run.py`
Expected: the new rules tests fail and `Window.lua` can't be opened.

- [ ] **Step 3: Write `Window.lua` and split the placement out of `UI.lua`**

Create `Window.lua`:

````lua
-- Where the content (UI.lua) is shown: FirstListing's own window, or a tab at the bottom of
-- Blizzard's AH when the setting is on, LibAHTab is loaded (Auctionator ships it) and Blizzard's
-- window is on screen. Other AH addons park that window far off screen while theirs is open.
local _, ns = ...
local R = ns.Rules

local TAB_ID = "FirstListing"
local content, window, holder
local host            -- "window" | "tab": where the content is now
local atAH = false
local openedAt        -- when this AH visit started
local closed = false  -- the user closed the window this visit

local function tabLib()
  return LibStub and LibStub("LibAHTab-1-0", true) or nil
end
function ns.TabAvailable() return tabLib() ~= nil end

-- The automatic scan, once the owned-list read on AH open has had a moment. Asked for when the
-- window opens or the tab is selected, never when the content moves (a scan clears typed prices).
local function scanSoon()
  C_Timer.After(0.6, function()
    if atAH and content:IsVisible() then ns.AutoScan() end
  end)
end

-- ---------------------------------------------------------------------------------------------
-- The two hosts
-- ---------------------------------------------------------------------------------------------
local function closeWindow()
  closed = true
  window:Hide()
end

local function openWindow()
  closed = false
  window:Show()
  scanSoon()
end

local function makeWindow()
  if window then return end
  window = CreateFrame("Frame", "FirstListingWindow", UIParent, "BackdropTemplate")
  window:Hide()
  window:SetSize(840, 500)
  window:SetFrameStrata("HIGH") -- as Profiteer's main window, or ours could open underneath it
  window:SetToplevel(true)
  window:SetFrameLevel(1000) -- Profiteer lifts its windows (to 910 at most) shortly after they open
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:SetDontSavePosition(true) -- ns.db.window keeps it
  window:EnableMouse(true)
  if window.SetBackdrop then
    window:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    window:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
  end
  local w = ns.db.window
  if w and w.point then
    window:SetPoint(w.point, UIParent, w.rel or w.point, w.x or 0, w.y or 0)
  else
    window:SetPoint("CENTER")
  end

  local bar = CreateFrame("Frame", nil, window)
  bar:SetPoint("TOPLEFT", 4, -4)
  bar:SetPoint("TOPRIGHT", -30, -4)
  bar:SetHeight(20)
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() window:StartMoving() end)
  bar:SetScript("OnDragStop", function()
    window:StopMovingOrSizing()
    local point, _, rel, x, y = window:GetPoint()
    ns.db.window = { point = point, rel = rel, x = x, y = y }
  end)
  window.bar = bar
  local title = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("LEFT", 8, 0)
  title:SetText("FirstListing")

  window.close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
  window.close:SetPoint("TOPRIGHT", 0, 0)
  window.close:SetScript("OnClick", closeWindow)
end

-- LibAHTab shows and hides the frame it's given, so it gets this holder, never the content.
local function makeTab()
  if holder then return end
  holder = CreateFrame("Frame", nil, AuctionHouseFrame)
  holder:Hide()
  holder:SetAllPoints()
  holder.note = holder:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  holder.note:SetPoint("CENTER")
  holder.note:SetText("FirstListing is in its own window.")
  holder:SetScript("OnShow", function() if host == "tab" then scanSoon() end end)
  tabLib():CreateTab(TAB_ID, holder, "FirstListing", "FirstListing")
end

local function attach(parent, bottom)
  content:SetParent(parent)
  content:ClearAllPoints()
  content:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, -26)
  content:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -4, bottom)
  content:Show()
end

local function setHost(new)
  if new == host then return end
  host = new
  if new == "tab" then
    makeTab()
    holder.note:Hide()
    if window then window:Hide() end
    attach(holder, 27) -- the same content area as Auctionator's tabs
  else
    makeWindow()
    if holder then holder.note:Show() end
    attach(window, 4)
    if not closed then window:Show() end
    -- another addon moved Blizzard's window as the AH opened: this is still the opening
    if GetTime() - openedAt < 1 then scanSoon() end
  end
end

-- ---------------------------------------------------------------------------------------------
-- Which host
-- ---------------------------------------------------------------------------------------------
-- Whether Blizzard's AH window is on screen; nil while its layout isn't ready.
local function ahOnScreen()
  local f = AuctionHouseFrame
  local l, r, t, b = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
  if not (l and r and t and b) then return nil end
  local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
  return R.OnScreen(l * s, r * s, t * s, b * s, UIParent:GetWidth(), UIParent:GetHeight())
end

local function place(isRetry)
  if not (atAH and ns.AHOpen()) then return end
  if not content then content = ns.BuildContent(UIParent) end
  local on = ahOnScreen()
  if on == nil then
    on = host == "tab" -- keep the host (the window when there is none yet), and look once more
    if not isRetry then C_Timer.After(0.1, function() place(true) end) end
  end
  setHost(R.Host(ns.settings.useTab, ns.TabAvailable(), on))
  -- LibAHTab can't remove a tab, only its button can be hidden
  if holder then tabLib():GetButton(TAB_ID):SetShown(ns.settings.useTab) end
end
function ns.PlaceContent() place() end

local hooked, pending = nil, false
local function watchFrame()
  if hooked == AuctionHouseFrame then return end
  hooked = AuctionHouseFrame
  hooksecurefunc(AuctionHouseFrame, "SetPoint", function()
    if pending or not atAH then return end
    pending = true
    C_Timer.After(0, function() pending = false; place() end)
  end)
end

-- ---------------------------------------------------------------------------------------------
-- Show, toggle, open and close with the AH
-- ---------------------------------------------------------------------------------------------
function ns.Show()
  if not (atAH and ns.AHOpen()) then return ns.Print("open the Auction House first.") end
  place()
  if host == "tab" then tabLib():SetSelected(TAB_ID) else openWindow() end
end

-- Key binding (Bindings.xml)
function FirstListing_Toggle()
  if host == "window" and window:IsShown() then closeWindow() else ns.Show() end
end

ns.On("AUCTION_HOUSE_SHOW", function()
  atAH, closed, openedAt = true, false, GetTime()
  -- next frame, so Auctionator's tabs come first
  C_Timer.After(0, function()
    if not (atAH and ns.AHOpen()) then return end
    watchFrame()
    openedAt = GetTime() -- the first open of a session can take over a second to get here
    place()
    if host == "window" and not window:IsShown() then openWindow() end
  end)
end)

ns.On("AUCTION_HOUSE_CLOSED", function()
  atAH = false
  if window then window:Hide() end
end)
````

`Rules.lua`:

````diff
--- a/Rules.lua
+++ b/Rules.lua
@@ -200,6 +200,17 @@
   return false
 end
 
+-- Whether any of a frame (edges in screen units) is on the screen; nil while an edge isn't known.
+function Rules.OnScreen(left, right, top, bottom, screenW, screenH)
+  if not (left and right and top and bottom and screenW and screenH) then return nil end
+  return right > 0 and left < screenW and top > 0 and bottom < screenH
+end
+
+-- Where the content goes: "tab" or "window".
+function Rules.Host(tabWanted, tabAvailable, ahOnScreen)
+  return tabWanted and tabAvailable and ahOnScreen and "tab" or "window"
+end
+
 -- "1g 2s 3c", "2s", "15" (copper) -> copper; nil when empty, unreadable or zero.
 function Rules.ParseMoney(text)
   if type(text) ~= "string" then return nil end
````

`UI.lua`:

````diff
--- a/UI.lua
+++ b/UI.lua
@@ -1,6 +1,5 @@
--- The FirstListing tab: registered with LibAHTab (Auctionator ships it) so it sits with
--- Auctionator's tabs at the bottom of the AH and draws inside AuctionHouseFrame. Without
--- LibAHTab it falls back to a panel docked right of the AH.
+-- What FirstListing shows: the toolbar, the rows and the settings popup, built once as one frame.
+-- Window.lua decides where it goes (its own window, or an AH tab).
 -- Top: Scan, progress, Post Next, settings, show ignored. Below: one row per item.
 local _, ns = ...
 
@@ -320,6 +319,20 @@
     "Supply starts past this many of other sellers' units; fewer cheap units than this can be bait. "
       .. "With this many or fewer listed, a recent price from your price addon is used instead, if you have one.")
 
+  -- only when LibAHTab is loaded (Sync)
+  p.tab = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
+  p.tab:SetSize(22, 22)
+  p.tab:SetPoint("TOPLEFT", 10, -142)
+  local tl = text(p.tab, "GameFontNormalSmall")
+  tl:SetPoint("LEFT", p.tab, "RIGHT", 2, 0)
+  tl:SetText("Show as an Auction House tab")
+  p.tab:SetScript("OnClick", function(self)
+    ns.settings.useTab = self:GetChecked() and true or false
+    ns.PlaceContent()
+  end)
+  tip(p.tab, "Show as an Auction House tab", "A tab at the bottom of Blizzard's Auction House instead of a "
+    .. "window. While another addon keeps Blizzard's window off screen, the window is used.")
+
   local close = button(p, "Close", 60, 20)
   close:SetPoint("BOTTOMRIGHT", -10, 10)
   close:SetScript("OnClick", function() p:Hide() end)
@@ -333,15 +346,21 @@
     self.maxAhead:SetText(ns.settings.maxItemsAhead)
     self.pct:SetText(ns.settings.baitPct)
     self.depth:SetText(ns.settings.baitDepth)
-  end
-  p:SetScript("OnShow", function(self) self:Sync() end)
+    self.tab:SetChecked(ns.settings.useTab)
+    self.tab:SetShown(ns.TabAvailable())
+    self:SetHeight(ns.TabAvailable() and 206 or 178)
+  end
+  p:SetScript("OnShow", function(self)
+    self:SetFrameStrata("DIALOG") -- moving to another host may have changed it
+    self:Sync()
+  end)
   return p
 end
 
 -- ---------------------------------------------------------------------------------------------
 -- The frame
 -- ---------------------------------------------------------------------------------------------
-local function build(parent)
+function ns.BuildContent(parent)
   frame = CreateFrame("Frame", "FirstListingFrame", parent)
   frame:EnableMouseWheel(true)
 
@@ -410,58 +429,7 @@
   frame.empty:SetPoint("CENTER")
   frame.empty:SetText("Nothing to post: no sellable items in your bags and no auctions listed.")
 
-  frame:SetScript("OnShow", function()
-    refresh()
-    -- after the owned list read on AH open has had a moment
-    C_Timer.After(0.6, function() if frame:IsVisible() then ns.AutoScan() end end)
-  end)
-  frame:SetScript("OnSizeChanged", function() refresh() end)
-end
-
--- ---------------------------------------------------------------------------------------------
--- Placement: an AH tab (LibAHTab), or a docked panel without it
--- ---------------------------------------------------------------------------------------------
-local TAB_ID = "FirstListing"
-local placed = false
-
-local function place()
-  if placed or not AuctionHouseFrame then return end
-  placed = true
-  local lib = LibStub and LibStub("LibAHTab-1-0", true)
-  if lib then
-    build(AuctionHouseFrame)
-    -- the same content area as Auctionator's tabs
-    frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 4, -26)
-    frame:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -4, 27)
-    lib:CreateTab(TAB_ID, frame, "FirstListing", "FirstListing")
-    ns.tabMode = "tab"
-  else
-    build(UIParent)
-    frame:SetSize(840, 500)
-    frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, 0)
-    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -1)
-    bg:SetAllPoints()
-    bg:SetColorTexture(0.05, 0.05, 0.05, 0.92)
-    ns.tabMode = "panel"
-    AuctionHouseFrame:HookScript("OnHide", function() frame:Hide() end)
-  end
-end
-
-function ns.ShowTab()
-  if not ns.AHOpen() then return ns.Print("open the Auction House first.") end
-  place()
-  if ns.tabMode == "tab" then
-    LibStub("LibAHTab-1-0"):SetSelected(TAB_ID)
-  else
-    frame:Show()
-  end
+  frame:SetScript("OnShow", refresh)
+  frame:SetScript("OnSizeChanged", refresh)
+  return frame
 end
-
-ns.On("AUCTION_HOUSE_SHOW", function()
-  -- next frame, so Auctionator's tabs come first
-  C_Timer.After(0, function()
-    place()
-    if ns.tabMode == "panel" then frame:Show() end
-    refresh()
-  end)
-end)
````

`Core.lua`:

````diff
--- a/Core.lua
+++ b/Core.lua
@@ -11,6 +11,7 @@
     baitPct = 75,       -- other sellers' units below this % of where supply starts are bait
     baitDepth = 5,      -- supply "starts" past this many of other sellers' units
     showIgnored = false,
+    useTab = false,     -- show as a tab of Blizzard's AH (needs LibAHTab) instead of a window
   },
   ignore = {}, -- [itemKeyString] = true
   qty = {},    -- [itemKeyString] = how many to post
@@ -153,17 +154,18 @@
   if msg == "scan" then
     if ns.ScanAll then ns.ScanAll() end
   elseif msg == "show" then
-    if ns.ShowTab then ns.ShowTab() end
+    if ns.Show then ns.Show() end
   elseif msg == "trace" then
     if ns.Trace then ns.Trace.Toggle() end
   elseif msg:find("^dump") then
     ns.Dump(msg:match("^dump%s*(.*)$"))
   else
-    ns.Print("open the Auction House and pick the FirstListing tab. /fl scan scans every row; "
-      .. "/fl show opens the tab. /fl dump <name> prints an item's scan rows and your auctions. "
+    ns.Print("opens with the Auction House. /fl scan scans every row; "
+      .. "/fl show brings the window (or tab) back. /fl dump <name> prints an item's scan rows and your auctions. "
       .. "/fl trace records who sends AH requests (again to stop).")
   end
 end
 
 BINDING_HEADER_FIRSTLISTING = "FirstListing"
 BINDING_NAME_FIRSTLISTING_POSTNEXT = "Post Next"
+BINDING_NAME_FIRSTLISTING_TOGGLE = "Show / Hide FirstListing"
````

`Bindings.xml`:

````diff
--- a/Bindings.xml
+++ b/Bindings.xml
@@ -2,4 +2,7 @@
   <Binding name="FIRSTLISTING_POSTNEXT" header="FIRSTLISTING" category="ADDONS">
     FirstListing_PostNext()
   </Binding>
+  <Binding name="FIRSTLISTING_TOGGLE" header="FIRSTLISTING" category="ADDONS">
+    FirstListing_Toggle()
+  </Binding>
 </Bindings>
````

`FirstListing.toc`:

````diff
--- a/FirstListing.toc
+++ b/FirstListing.toc
@@ -1,6 +1,6 @@
 ## Interface: 16001
 ## Title: FirstListing
-## Notes: Keep the front listing on the Auction House: see where your auctions stand, post, cancel and collect AH mail from one tab.
+## Notes: Keep the front listing on the Auction House: see where your auctions stand, post, cancel and collect AH mail from one window.
 ## Author: 42nd Design
 ## Version: @project-version@
 ## OptionalDeps: Auctionator, TradeSkillMaster, Countinghouse, ForeverProfiteer
@@ -14,5 +14,6 @@
 Scanner.lua
 Actions.lua
 UI.lua
+Window.lua
 Mail.lua
 Trace.lua
````

- [ ] **Step 4: Verify and commit**

Run: `uv run --with lupa python3 tests/run.py` and `uv run --with lupa python3 tests/syntax.py`
Expected: `99 passed, 0 failed` and `syntax ok`

```bash
git add Window.lua Rules.lua UI.lua Core.lua Bindings.xml FirstListing.toc tests
git commit -m "Own window, with the Auction House tab as an option"
```


### Task 3: Docs and in-game check

**Goal:** The README and checklist match the new behavior, and the user can test it in game.

**Files:**
- Modify: `README.md`
- Modify: `docs/TESTING.md`

**Acceptance Criteria:**
- [ ] The README says no other AH addon is required
- [ ] The checklist covers the window, the tab, prices and Profiteer

**Verify:** `uv run --with lupa python3 tests/run.py` and `uv run --with lupa python3 tests/syntax.py` → unchanged from Task 2; then the user goes through `docs/TESTING.md`

**Steps:**

- [ ] **Step 1: Update the docs**

`README.md`:

````diff
--- a/README.md
+++ b/README.md
@@ -1,13 +1,16 @@
 # FirstListing
 
 A WoW Forever addon for bank alts. On Forever only the front listing of an item sells, and at
-equal price the newest auction sorts first. FirstListing is one Auction House tab that shows
-where each of your auctions stands and gives a button for each fix: post at the front price,
+equal price the newest auction sorts first. FirstListing is one window that opens with the Auction House, shows
+where each of your auctions stands, and gives a button for each fix: post at the front price,
 cancel what's been passed, and collect the AH mail afterwards.
 
-Requires Auctionator (for its price history and the LibAHTab tab library).
+No other auction addon is required. With Auctionator, TSM, Countinghouse or Forever Profiteer
+installed, it asks them for a price when an item has nothing listed. With Auctionator it can also
+sit in a tab at the bottom of Blizzard's Auction House (Settings > Show as an Auction House tab).
 
 - Design: `docs/superpowers/specs/2026-12-01-firstlisting-design.md`
+- Window and price sources: `docs/superpowers/specs/2026-12-27-standalone-window-design.md`
 - In-game checklist: `docs/TESTING.md`
 - Tests: `uv run --with lupa python3 tests/run.py` and `uv run --with lupa python3 tests/syntax.py`
 - Deploy to the game (WSL): `scripts/deploy.sh`, then `/reload`
````

`docs/TESTING.md`:

````diff
--- a/docs/TESTING.md
+++ b/docs/TESTING.md
@@ -1,15 +1,29 @@
 # In-game test checklist
 
 Deploy with `scripts/deploy.sh`, `/reload`, and turn on Lua errors (`/console scriptErrors 1` or BugSack).
-Do this on the bank alt, with Auctionator (and Subassembly) enabled.
+Do this on the bank alt, with the AH addons you normally use enabled, except where a check says otherwise.
 
-## The tab
-- [ ] Open the AH. A **FirstListing** tab sits after Auctionator's tabs at the bottom. Clicking it shows the panel inside the AH; clicking Browse or an Auctionator tab hides it.
-- [ ] Subassembly's planner still docks to the right of the AH, with no overlap.
+## The window
+- [ ] Open the AH with every other AH addon disabled: no Lua errors, the window opens, and scan, post and cancel work.
+- [ ] Drag it by the title bar, `/reload`, reopen the AH: it's where you left it. The X hides it until the next visit; `/fl show` or the **Show / Hide FirstListing** key brings it back. Closing the AH closes it.
+- [ ] With Profiteer: after a `/reload`, the first AH open puts the window over Profiteer's, it's still in front 3 seconds later, and it can be clicked. Clicking Profiteer brings Profiteer forward. The X leaves Profiteer and the AH open; closing Profiteer closes both.
+- [ ] With Profiteer, post and cancel from the window. **Check** a post that asks for confirmation: is Blizzard's prompt visible?
+- [ ] With Profiteer, start its full scan, then a FirstListing scan. **Check:** do both finish? (If not, FirstListing has to wait for it.)
 - [ ] Rows: every sellable item in your bags (no soulbound, quest or grey items), plus anything you have listed but no longer carry.
+- [ ] Where Subassembly docks with Profiteer open (probably off screen: its own fix).
+
+## The tab (needs Auctionator)
+- [ ] Settings has **Show as an Auction House tab**, off. Without Auctionator the checkbox isn't there.
+- [ ] Tick it: the window closes and a **FirstListing** tab sits after Auctionator's tabs. Clicking it shows the panel inside the AH; clicking Browse or an Auctionator tab hides it. Untick it: the window is back and the tab button is gone.
+- [ ] Ticked, with Profiteer: the window is used while Profiteer is up. Its **Blizzard AH** button moves FirstListing to the tab; going back to Profiteer brings the window back. A typed price survives, and no scan starts.
+- [ ] The Settings popup draws on top in the window and in the tab, also after a move.
+
+## Prices
+- [ ] An item with nothing listed: the tooltip names the addon the price came from.
+- [ ] "of the Bear" gear with nothing listed doesn't suggest the plain item's price.
 
 ## Scan
-- [ ] Clicking the FirstListing tab starts a scan by itself. Switch away and back within a minute: no second scan. The toolbar sits clear of the auctioneer portrait.
+- [ ] Opening the AH (or, with the tab option, selecting the tab) starts a scan by itself. Hide and show it within a minute: no second scan. The toolbar sits clear of the auctioneer portrait.
 - [ ] **Scan** shows "Scanning n/N", then every row has a status. No row stays *not scanned* unless the AH dropped it.
 - [ ] While it scans, click an item in Auctionator's Selling tab: both searches finish, nothing errors.
 - [ ] An item you're in front on says *front* and Ahead 0. Have an alt post one at your price: rescan says *undercut* with Ahead 1 (a newer auction at the same price sorts first).
````

- [ ] **Step 2: Commit**

```bash
git add README.md docs/TESTING.md
git commit -m "Docs: the window, the optional tab and price sources"
```

- [ ] **Step 3: Deploy for the in-game check**

Ask the user first: `scripts/deploy.sh` replaces the installed FirstListing (an older build).

Run: `scripts/deploy.sh`
Expected: `Deployed <version> to /mnt/e/World of Warcraft/_forever_/Interface/AddOns/FirstListing. /reload in game.`

A new file (`Prices.lua`, `Window.lua`) may need a full client restart rather than `/reload`. The user then works through `docs/TESTING.md`. The two open questions there are the post confirmation prompt while Blizzard's window is off screen, and scanning during a Profiteer full scan.

