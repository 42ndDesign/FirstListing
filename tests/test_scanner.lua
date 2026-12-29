-- Scanner and Actions against a stubbed C_AuctionHouse.
local FILES = { "Core.lua", "Rules.lua", "Protected.lua", "Prices.lua", "Inventory.lua", "Scanner.lua", "Actions.lua" }

local ORE = { itemID = 2770, itemSuffix = 0, itemLevel = 0, battlePetSpeciesID = 0 }
local SWORD = { itemID = 900, itemSuffix = 7, itemLevel = 20, battlePetSpeciesID = 0 }
local ORE_KEY, SWORD_KEY = "2770 0 0 0", "900 7 20 0"

-- A fake AH. state.commodity[itemID] = { rows = {...}, full = bool, pages = {...} }
local function fakeAH()
  local st = {
    sent = {}, owned = {}, ownedQueries = 0, ready = true, cancelled = {}, posted = {},
    commodity = {}, item = {}, keyInfo = { [2770] = { itemName = "Copper Ore", isCommodity = true },
                                           [900] = { itemName = "Sword", isCommodity = false } },
  }
  local AH = {}
  AH.IsThrottledMessageSystemReady = function() return st.ready end
  AH.GetItemKeyInfo = function(k) return st.keyInfo[k.itemID] end
  AH.MakeItemKey = function(id) return { itemID = id, itemSuffix = 0, itemLevel = 0, battlePetSpeciesID = 0 } end
  AH.SendSearchQuery = function(k) st.sent[#st.sent + 1] = k end
  AH.QueryOwnedAuctions = function() st.ownedQueries = st.ownedQueries + 1 end
  AH.GetNumOwnedAuctions = function() return #st.owned end
  AH.GetOwnedAuctionInfo = function(i) return st.owned[i] end
  AH.GetNumCommoditySearchResults = function(id) return #(st.commodity[id] and st.commodity[id].rows or {}) end
  AH.GetCommoditySearchResultInfo = function(id, i) return st.commodity[id].rows[i] end
  AH.HasSearchResults = function(k)
    local c = st.commodity[k.itemID] or st.item[k.itemID]
    return c ~= nil and c.has ~= false
  end
  AH.HasFullCommoditySearchResults = function(id) return st.commodity[id].full end
  AH.GetCommoditySearchResultsQuantity = function(id)
    local n = 0
    for _, r in ipairs(st.commodity[id].rows) do n = n + r.quantity end
    return n
  end
  AH.RequestMoreCommoditySearchResults = function(id)
    st.more = (st.more or 0) + 1
    local c = st.commodity[id]
    local nextPage = table.remove(c.pages or {}, 1)
    if nextPage then
      for _, r in ipairs(nextPage) do c.rows[#c.rows + 1] = r end
      c.full = #(c.pages) == 0
    end
  end
  AH.GetNumItemSearchResults = function(k) return #(st.item[k.itemID] and st.item[k.itemID].rows or {}) end
  AH.GetItemSearchResultInfo = function(k, i) return st.item[k.itemID].rows[i] end
  AH.HasFullItemSearchResults = function(k) return st.item[k.itemID].full end
  AH.GetItemSearchResultsQuantity = function(k) return #st.item[k.itemID].rows end
  AH.RequestMoreItemSearchResults = function() end
  AH.CancelAuction = function(id) st.cancelled[#st.cancelled + 1] = id end
  AH.GetItemCommodityStatus = function() return st.postCommodity and 2 or 1 end
  AH.PostCommodity = function(loc, d, q, p) st.posted[#st.posted + 1] = { kind = "c", d = d, q = q, p = p } end
  AH.PostItem = function(loc, d, q, bid, p) st.posted[#st.posted + 1] = { kind = "i", d = d, q = q, bid = bid, p = p } end
  return AH, st
end

local function setup(bagItems)
  local AH, st = fakeAH()
  local ahFrame = { IsShown = function() return true end }
  local ns = load_addon(FILES, {
    C_AuctionHouse = AH,
    AuctionHouseFrame = ahFrame,
    C_Item = { GetItemNameByID = function() return "Copper Ore" end },
    ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end },
    C_Container = {
      GetContainerNumSlots = function(bag) return bag == 0 and #(bagItems or {}) or 0 end,
      GetContainerItemInfo = function(bag, slot) return bagItems and bagItems[slot] end,
    },
  })
  -- bag slots map to item keys by itemID
  AH.GetItemKeyFromItem = function(loc)
    local it = bagItems[loc.slot]
    return it.itemID == 2770 and ORE or SWORD
  end
  fire("ADDON_LOADED", "FirstListing")
  return ns, AH, st
end

local function oreRow(ns) return { key = ORE_KEY, itemKey = ORE } end

test("scan: owned list first, then search; foreign results ignored", function()
  local ns, AH, st = setup({})
  st.commodity[2770] = { rows = { { unitPrice = 100, quantity = 3 } }, full = true }
  ns.Scanner.ScanAll({ oreRow(ns) })
  eq(st.ownedQueries, 1)
  eq(#st.sent, 0, "no search before the owned list")
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  eq(#st.sent, 1)
  -- someone else's search result (Auctionator) is ignored
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 9999)
  eq(ns.scans[ORE_KEY], nil)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  truthy(ns.scans[ORE_KEY], "scanned")
  eq(ns.scans[ORE_KEY].results[1].unit, 100)
  eq(ns.Scanner.IsRunning(), false)
end)

test("scan: waits for the throttle", function()
  local ns, AH, st = setup({})
  st.ready = false
  ns.Scanner.ScanAll({ oreRow(ns) })
  eq(st.ownedQueries, 0)
  st.ready = true
  advance(0.5)
  eq(st.ownedQueries, 1)
end)

test("scan: a dropped search is sent again, then given up", function()
  local ns, AH, st = setup({})
  ns.Scanner.ScanAll({ oreRow(ns) })
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  eq(#st.sent, 1)
  advance(8.1)
  eq(#st.sent, 2, "resent after timeout")
  advance(8.1)
  eq(ns.scans[ORE_KEY], nil, "stays not scanned")
  eq(ns.Scanner.IsRunning(), false)
end)

test("scan: an empty answer is sent again", function()
  local ns, AH, st = setup({})
  st.commodity[2770] = { rows = {}, full = false }
  ns.Scanner.ScanAll({ oreRow(ns) })
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  eq(#st.sent, 2)
end)

test("scan: pages until my front-most auction is seen", function()
  local ns, AH, st = setup({})
  st.owned = { { auctionID = 5, itemKey = ORE, buyoutAmount = 120, quantity = 1, status = 0 } }
  st.commodity[2770] = {
    rows = { { unitPrice = 100, quantity = 0 + 1 } }, full = false,
    pages = { { { unitPrice = 120, quantity = 1, numOwnerItems = 1, auctionID = 5 } }, { { unitPrice = 200, quantity = 9 } } },
  }
  ns.settings.maxItemsAhead = 5
  ns.Scanner.ScanAll({ oreRow(ns) })
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  eq(st.more, 1, "asked for more")
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  eq(st.more, 1, "stopped once mine was seen")
  local scan = ns.scans[ORE_KEY]
  eq(scan.full, false)
  local by = ns.Rules.ItemsAhead(scan.results, scan.full, { [120] = true })
  eq(by[120].ahead, 1); eq(by[120].partial, false)
end)

test("scan: item rows filtered by key", function()
  local ns, AH, st = setup({})
  local other = { itemID = 900, itemSuffix = 8, itemLevel = 20, battlePetSpeciesID = 0 }
  st.item[900] = { rows = {
    { itemKey = other, buyoutAmount = 10, quantity = 1, owners = {} },
    { itemKey = SWORD, buyoutAmount = 50, quantity = 1, owners = {} },
  }, full = true }
  ns.Scanner.ScanAll({ { key = SWORD_KEY, itemKey = SWORD } })
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  fire("ITEM_SEARCH_RESULTS_UPDATED", SWORD)
  eq(#ns.scans[SWORD_KEY].results, 1)
  eq(ns.scans[SWORD_KEY].results[1].unit, 50)
end)

test("scan: AH close aborts; unreached rows stay not scanned", function()
  local ns, AH, st = setup({})
  ns.Scanner.ScanAll({ oreRow(ns), { key = SWORD_KEY, itemKey = SWORD } })
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  fire("AUCTION_HOUSE_CLOSED")
  eq(ns.Scanner.IsRunning(), false)
  st.commodity[2770] = { rows = { { unitPrice = 1, quantity = 1 } }, full = true }
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  eq(ns.scans[ORE_KEY], nil)
end)

local ORE_BAG = { { itemID = 2770, stackCount = 20, hyperlink = "|Hitem:2770|h[Copper Ore]|h", quality = 1 } }

test("post: commodity, buyout at the front price, then busy until created", function()
  local ns, AH, st = setup(ORE_BAG)
  st.postCommodity = true
  st.commodity[2770] = { rows = { { unitPrice = 100, quantity = 3 } }, full = true }
  ns.Scanner.ScanAll(ns.BuildRows())
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  local row = ns.RowFor(ORE_KEY)
  eq(row.status, "notListed"); eq(row.price, 100)
  truthy(ns.Actions.PostNext(), "posted")
  eq(#st.posted, 1); eq(st.posted[1].kind, "c"); eq(st.posted[1].p, 100); eq(st.posted[1].q, 1); eq(st.posted[1].d, 1)
  eq(ns.Actions.IsBusy(), true)
  eq(ns.Actions.Post(row), false, "no second action while busy")
  local q = st.ownedQueries
  fire("AUCTION_HOUSE_AUCTION_CREATED")
  eq(ns.Actions.IsBusy(), false)
  eq(st.ownedQueries, q + 1, "owned list read again")
end)

test("post: item posts with no bid", function()
  local ns, AH, st = setup({ { itemID = 900, stackCount = 1, hyperlink = "|Hitem:900|h[Sword]|h", quality = 2 } })
  local row = { key = SWORD_KEY, itemKey = SWORD, price = 500, bags = 1, qty = 1 }
  truthy(ns.Actions.Post(row))
  eq(st.posted[1].kind, "i"); eq(st.posted[1].bid, nil); eq(st.posted[1].p, 500)
end)

test("busy: a scan pauses while busy and resumes after", function()
  local ns, AH, st = setup(ORE_BAG)
  local row = { key = ORE_KEY, itemKey = ORE, price = 100, bags = 20, qty = 1 }
  truthy(ns.Actions.Post(row))
  ns.Scanner.ScanAll({ { key = SWORD_KEY, itemKey = SWORD } })
  eq(st.ownedQueries, 0, "paused")
  fire("AUCTION_HOUSE_AUCTION_CREATED")
  eq(st.ownedQueries, 1, "resumed")
end)

test("busy: clears after 10 s without an answer", function()
  local ns, AH, st = setup(ORE_BAG)
  truthy(ns.Actions.Post({ key = ORE_KEY, itemKey = ORE, price = 100, bags = 20, qty = 1 }))
  advance(9.9)
  eq(ns.Actions.IsBusy(), true)
  advance(0.2)
  eq(ns.Actions.IsBusy(), false)
end)

test("cancel: one target per click, by auction ID", function()
  local ns, AH, st = setup(ORE_BAG)
  st.owned = {
    { auctionID = 11, itemKey = ORE, buyoutAmount = 120, quantity = 1, status = 0 },
    { auctionID = 12, itemKey = ORE, buyoutAmount = 120, quantity = 1, status = 0, bidder = "x" },
    { auctionID = 13, itemKey = ORE, buyoutAmount = 120, quantity = 1, status = 0 },
  }
  st.commodity[2770] = { rows = { { unitPrice = 100, quantity = 2 }, { unitPrice = 120, quantity = 2, numOwnerItems = 2 } }, full = true }
  ns.Scanner.ScanAll(ns.BuildRows())
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  local row = ns.RowFor(ORE_KEY)
  eq(row.status, "undercut"); eq(row.ahead, 2); eq(#row.targets, 2)
  truthy(ns.Actions.Cancel(row))
  eq(st.cancelled[1], 11)
  eq(ns.Actions.Cancel(row), false, "busy")
  fire("AUCTION_CANCELED")
  eq(ns.Actions.IsBusy(), false)
end)

test("scan skips ignored rows even when they're shown", function()
  local ns, AH, st = setup(ORE_BAG)
  ns.db.ignore[ORE_KEY] = true
  ns.settings.showIgnored = true
  eq(#ns.BuildRows(), 1, "shown")
  ns.ScanAll()
  eq(ns.Scanner.total, 0, "not queued")
end)

test("auto scan when the tab opens: once, then not again within a minute", function()
  local ns, AH, st = setup(ORE_BAG)
  eq(ns.AutoScan(), true)
  eq(ns.Scanner.total, 1)
  eq(ns.AutoScan(), false, "already running")
  ns.Scanner.Abort()
  advance(30)
  eq(ns.AutoScan(), false, "scanned 30 s ago")
  advance(31)
  eq(ns.AutoScan(), true, "a minute later it scans again")
  fire("AUCTION_HOUSE_CLOSED")
  eq(ns.AutoScan(), true, "a new AH visit scans straight away")
end)

test("two of mine at one price, someone between: front, with Cancel (1)", function()
  local ns, AH, st = setup(ORE_BAG)
  st.owned = {
    { auctionID = 1, itemKey = ORE, buyoutAmount = 100, quantity = 1, status = 0 },
    { auctionID = 2, itemKey = ORE, buyoutAmount = 100, quantity = 1, status = 0 },
  }
  st.commodity[2770] = { rows = {
    { unitPrice = 100, quantity = 1, numOwnerItems = 1, auctionID = 2 },
    { unitPrice = 100, quantity = 1, auctionID = 50 },
    { unitPrice = 100, quantity = 1, numOwnerItems = 1, auctionID = 1 },
  }, full = true }
  ns.Scanner.ScanAll(ns.BuildRows())
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  local row = ns.RowFor(ORE_KEY)
  eq(row.status, "front")
  eq(#row.targets, 1); eq(row.targets[1].auctionID, 1)
end)

test("hovering an action holds the scan; leaving resumes it", function()
  local ns, AH, st = setup({})
  st.commodity[2770] = { rows = { { unitPrice = 100, quantity = 3 } }, full = true }
  ns.Scanner.Hold(true)
  ns.Scanner.ScanAll({ oreRow(ns), { key = SWORD_KEY, itemKey = SWORD } })
  eq(st.ownedQueries, 0, "held: nothing sent")
  ns.Scanner.Hold(false)
  eq(st.ownedQueries, 1, "resumed")
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  eq(#st.sent, 1)
  -- a hold while a search is out lets that search finish, then sends nothing new
  ns.Scanner.Hold(true)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  truthy(ns.scans[ORE_KEY])
  advance(1)
  eq(#st.sent, 1, "sword waits")
  ns.Scanner.Hold(false)
  advance(0.1)
  eq(#st.sent, 2)
end)

test("a held scan lets go by itself after a few seconds", function()
  local ns, AH, st = setup({})
  ns.Scanner.Hold(true)
  ns.Scanner.ScanAll({ oreRow(ns) })
  advance(5.1)
  eq(st.ownedQueries, 1)
end)

test("posting the last of an item keeps its row until the owned list has the auction", function()
  local bag = { { itemID = 2770, stackCount = 1, hyperlink = "|Hitem:2770|h[Copper Ore]|h", quality = 1 } }
  local ns, AH, st = setup(bag)
  st.postCommodity = true
  local row = ns.RowFor(ORE_KEY)
  row.price = 100
  truthy(ns.Actions.Post(row), "posted")
  table.remove(bag, 1) -- the bags empty at once
  fire("OWNED_AUCTIONS_UPDATED") -- someone else's owned read, before the post finished
  truthy(ns.RowFor(ORE_KEY), "row kept while the post is out")
  fire("AUCTION_HOUSE_AUCTION_CREATED")
  advance(0.1)
  st.owned = { { auctionID = 9, itemKey = ORE, itemLink = bag.link, buyoutAmount = 100, quantity = 1, status = 0 } }
  fire("OWNED_AUCTIONS_UPDATED")
  local r = ns.RowFor(ORE_KEY)
  truthy(r, "row still there, now from the owned list")
  eq(r.listed, true)
  eq(next(ns.keep), nil, "kept row let go")
end)

test("a failed last post lets the row go at the next owned read", function()
  local bag = { { itemID = 2770, stackCount = 1, hyperlink = "|Hitem:2770|h[Copper Ore]|h", quality = 1 } }
  local ns, AH, st = setup(bag)
  st.postCommodity = true
  local row = ns.RowFor(ORE_KEY)
  row.price = 100
  truthy(ns.Actions.Post(row))
  table.remove(bag, 1)
  fire("UI_ERROR_MESSAGE")
  advance(0.1)
  fire("OWNED_AUCTIONS_UPDATED")
  eq(ns.RowFor(ORE_KEY), nil)
end)

-- An addon that isn't FirstListing asks for the owned list (as Subassembly does after a post).
local function otherAddonAsks(AH) AH.QueryOwnedAuctions({}) end

local function postOne(ns, st)
  st.postCommodity = true
  st.commodity[2770] = { rows = { { unitPrice = 100, quantity = 3 } }, full = true }
  local row = ns.RowFor(ORE_KEY)
  row.price = 100
  truthy(ns.Actions.Post(row))
end

test("owned list after a post, alone: FirstListing asks for it", function()
  local ns, AH, st = setup(ORE_BAG)
  postOne(ns, st)
  local q = st.ownedQueries
  fire("AUCTION_HOUSE_AUCTION_CREATED")
  eq(st.ownedQueries, q + 1, "asked")
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  eq(#st.sent, 1, "then the item is searched")
end)

test("owned list after a post, another addon asked first: no second request", function()
  local ns, AH, st = setup(ORE_BAG)
  postOne(ns, st)
  st.ready = false -- the post's cooldown: FirstListing waits, the other addon gets in first
  local q = st.ownedQueries
  fire("AUCTION_HOUSE_AUCTION_CREATED")
  eq(st.ownedQueries, q, "waiting on the throttle")
  otherAddonAsks(AH)
  st.ready = true
  advance(0.4)
  eq(st.ownedQueries, q + 1, "only the other addon's request")
  eq(#st.sent, 0, "waits for that answer before searching")
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  eq(st.ownedQueries, q + 1, "still one")
  eq(#st.sent, 1, "item searched")
end)

test("another addon asked but no answer came: FirstListing asks itself", function()
  local ns, AH, st = setup(ORE_BAG)
  postOne(ns, st)
  st.ready = false
  local q = st.ownedQueries
  fire("AUCTION_HOUSE_AUCTION_CREATED")
  otherAddonAsks(AH)
  st.ready = true
  advance(0.4)
  eq(st.ownedQueries, q + 1)
  advance(6)
  eq(st.ownedQueries, q + 2, "asked after the timeout")
end)

test("an answer to a request sent before the post doesn't count", function()
  local ns, AH, st = setup(ORE_BAG)
  otherAddonAsks(AH) -- before the post was sent
  postOne(ns, st)
  st.ready = false
  local q = st.ownedQueries
  fire("AUCTION_HOUSE_AUCTION_CREATED")
  fire("OWNED_AUCTIONS_UPDATED") -- its answer
  st.ready = true
  advance(0.4)
  eq(st.ownedQueries, q + 1, "FirstListing asks for a fresh one")
end)

test("cancel: drops the auction from the scan, reads the owned list, no search", function()
  local ns, AH, st = setup(ORE_BAG)
  st.owned = { { auctionID = 11, itemKey = ORE, buyoutAmount = 120, quantity = 2, status = 0 } }
  st.commodity[2770] = { rows = { { unitPrice = 100, quantity = 2, auctionID = 5 },
    { unitPrice = 120, quantity = 2, numOwnerItems = 2, auctionID = 11 } }, full = true }
  ns.Scanner.ScanAll(ns.BuildRows())
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  advance(0.1)
  eq(#st.sent, 1)
  local row = ns.RowFor(ORE_KEY)
  truthy(ns.Actions.Cancel(row))
  local q = st.ownedQueries
  fire("AUCTION_CANCELED")
  advance(0.1)
  eq(#ns.scans[ORE_KEY].results, 1, "my auction left the scan")
  eq(st.ownedQueries, q + 1, "owned list read")
  st.owned = {}
  fire("OWNED_AUCTIONS_UPDATED")
  advance(1)
  eq(#st.sent, 1, "no second search")
  eq(ns.RowFor(ORE_KEY).status, "notListed")
end)

test("opening the AH: one owned request when another addon asks first", function()
  local ns, AH, st = setup(ORE_BAG)
  fire("AUCTION_HOUSE_SHOW")
  advance(0.3)
  otherAddonAsks(AH)
  advance(0.1)
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.5)
  eq(st.ownedQueries, 1, "FirstListing used that answer")
  ns.Scanner.ScanAll(ns.BuildRows())
  advance(0.1)
  eq(st.ownedQueries, 1, "the scan used it too")
  eq(#st.sent, 1, "and went straight to searching")
end)

test("tab opened while the owned list is still coming: the auto scan still runs, owned rows included", function()
  local ns, AH, st = setup(ORE_BAG)
  st.owned = { { auctionID = 9, itemKey = SWORD, buyoutAmount = 500, quantity = 1, status = 0 } }
  st.item[900] = { rows = { { itemKey = SWORD, buyoutAmount = 500, quantity = 1, owners = { "player" }, auctionID = 9 } }, full = true }
  st.commodity[2770] = { rows = { { unitPrice = 100, quantity = 3 } }, full = true }
  fire("AUCTION_HOUSE_SHOW")
  advance(0.3)
  otherAddonAsks(AH) -- Subassembly asks first
  advance(0.3)        -- FirstListing waits on that answer
  eq(ns.AutoScan(), true, "the tab opened: scan")
  fire("OWNED_AUCTIONS_UPDATED") -- the answer, with an auction of an item no longer in the bags
  advance(0.1)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  advance(0.1)
  fire("ITEM_SEARCH_RESULTS_UPDATED", SWORD)
  advance(0.1)
  eq(#st.sent, 2, "both rows searched")
  eq(ns.Scanner.total, 2)
  eq(ns.RowFor(SWORD_KEY).status, "front")
end)

test("FirstListing asks in the same event another addon marks stale: that addon's request isn't needed", function()
  local ns, AH, st = setup(ORE_BAG)
  postOne(ns, st)
  local q = st.ownedQueries
  fire("AUCTION_HOUSE_AUCTION_CREATED") -- FirstListing asks at once
  eq(st.ownedQueries, q + 1)
  eq(ns.Scanner.asks > ns.Scanner.staleAsks, true, "a request since the post: others can skip theirs")
end)

test("post after a scan: assumed in front, no second search", function()
  local ns, AH, st = setup(ORE_BAG)
  st.postCommodity = true
  st.commodity[2770] = { rows = { { unitPrice = 100, quantity = 3, auctionID = 5 }, { unitPrice = 150, quantity = 2, auctionID = 6 } }, full = true }
  ns.Scanner.ScanAll(ns.BuildRows())
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  advance(0.1)
  eq(#st.sent, 1)
  local row = ns.RowFor(ORE_KEY)
  row.qty = 4
  truthy(ns.Actions.Post(row))
  fire("AUCTION_HOUSE_AUCTION_CREATED")
  advance(0.1)
  st.owned = { { auctionID = 9, itemKey = ORE, buyoutAmount = 100, quantity = 4, status = 0 } }
  fire("OWNED_AUCTIONS_UPDATED")
  advance(1)
  eq(#st.sent, 1, "no second search")
  local r = ns.RowFor(ORE_KEY)
  eq(r.status, "front"); eq(r.ahead, 0); eq(#r.targets, 0)
  eq(ns.scans[ORE_KEY].results[1].mine, 4, "my auction first")
end)

test("a post that fails searches the item again", function()
  local ns, AH, st = setup(ORE_BAG)
  st.postCommodity = true
  st.commodity[2770] = { rows = { { unitPrice = 100, quantity = 3 } }, full = true }
  ns.Scanner.ScanAll(ns.BuildRows())
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  advance(0.1)
  truthy(ns.Actions.Post(ns.RowFor(ORE_KEY)))
  fire("UI_ERROR_MESSAGE")
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  eq(#st.sent, 2, "searched again")
end)

test("after a post the buttons stay off until the owned list is in, even with the mouse on the button", function()
  local ns, AH, st = setup(ORE_BAG)
  st.postCommodity = true
  st.commodity[2770] = { rows = { { unitPrice = 100, quantity = 3 } }, full = true }
  ns.Scanner.ScanAll(ns.BuildRows())
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  advance(0.1)
  eq(ns.Scanner.WillSend(), false, "idle")
  ns.Scanner.Hold(true) -- pointing at Post
  truthy(ns.Actions.Post(ns.RowFor(ORE_KEY)))
  st.ready = false
  fire("AUCTION_HOUSE_AUCTION_CREATED")
  eq(ns.Scanner.WillSend(), true, "the owned read is next: buttons stay off")
  local q = st.ownedQueries
  st.ready = true
  fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  eq(st.ownedQueries, q + 1, "sent at once, despite the hold")
  eq(ns.Scanner.WillSend(), true, "waiting on the answer")
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  eq(ns.Scanner.WillSend(), false, "done")
end)

test("during a scan WillSend stays on between searches; a hold turns it off once the search is in", function()
  local ns, AH, st = setup({})
  st.commodity[2770] = { rows = { { unitPrice = 100, quantity = 3 } }, full = true }
  ns.Scanner.ScanAll({ oreRow(ns), { key = SWORD_KEY, itemKey = SWORD } })
  fire("OWNED_AUCTIONS_UPDATED")
  eq(ns.Scanner.WillSend(), true, "gap after the owned list")
  advance(0.1)
  ns.Scanner.Hold(true)
  eq(ns.Scanner.WillSend(), true, "a search is out")
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  eq(ns.Scanner.WillSend(), false, "held: the buttons may come on")
end)

local function scanOre(ns, st, rows)
  st.commodity[2770] = { rows = rows, full = true }
  ns.Scanner.ScanAll(ns.BuildRows())
  fire("OWNED_AUCTIONS_UPDATED")
  advance(0.1)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  advance(0.1)
end

test("bait: flagged beside the status; once I'm in front, Post greys out", function()
  local ns, AH, st = setup(ORE_BAG)
  scanOre(ns, st, { { unitPrice = 10, quantity = 2, auctionID = 1 }, { unitPrice = 100, quantity = 40, auctionID = 2 } })
  local row = ns.RowFor(ORE_KEY)
  truthy(row.bait, "bait"); eq(row.bait.units, 2); eq(row.status, "notListed")
  eq(ns.Rules.PickNext({ row }), nil, "Post Next skips it")
  eq(ns.Rules.CanPost(row, false), true, "Post is your call")
  -- I post at the bait price: now I'm in front, still flagged, and Post greys out
  st.owned = { { auctionID = 9, itemKey = ORE, buyoutAmount = 10, quantity = 1, status = 0 } }
  scanOre(ns, st, { { unitPrice = 10, quantity = 1, numOwnerItems = 1, auctionID = 9 },
    { unitPrice = 10, quantity = 2, auctionID = 1 }, { unitPrice = 100, quantity = 40, auctionID = 2 } })
  row = ns.RowFor(ORE_KEY)
  eq(row.status, "front"); truthy(row.bait)
  eq(ns.Rules.CanPost(row, false), false)
end)

test("bait: a pumped Auctionator price doesn't flag a normal market", function()
  local ns, AH, st = setup(ORE_BAG)
  _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 400 end } } }
  scanOre(ns, st, { { unitPrice = 100, quantity = 3 }, { unitPrice = 101, quantity = 30 } })
  eq(ns.RowFor(ORE_KEY).bait, nil)
  _G.Auctionator = nil
end)

test("bait: thin listings use the median of Auctionator's recent daily lows", function()
  local ns, AH, st = setup(ORE_BAG)
  local hist = { { minSeen = 400 }, { minSeen = 100 }, { minSeen = 105 }, { minSeen = 95 }, { minSeen = 100 } }
  _G.Auctionator = { Database = { GetPriceHistory = function(self, key) return key == "2770" and hist or {} end },
    API = { v1 = { GetAuctionPriceByItemLink = function() return 400 end } } }
  fire("AUCTION_HOUSE_SHOW")
  scanOre(ns, st, { { unitPrice = 80, quantity = 1 }, { unitPrice = 110, quantity = 2 } })
  eq(ns.RowFor(ORE_KEY).bait, nil, "80 is above 75% of the median 100 (but below 75% of the pumped 400)")
  _G.Auctionator = nil
end)

-- Protected sellers -------------------------------------------------------------------------
local function oreBag() return { { itemID = 2770, stackCount = 5, hyperlink = "[Copper Ore]", quality = 1 } } end
local function scanOre(rows, protect, owned)
  local ns, _, st = setup(oreBag())
  if protect then ns.Protect(protect) end
  st.owned = owned or {}
  st.commodity[2770] = { rows = rows, full = true }
  ns.Scanner.ScanAll({ oreRow(ns) })
  fire("OWNED_AUCTIONS_UPDATED"); advance(0.1)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  return ns, st
end
local function by(name, price) return { unitPrice = price, quantity = 2, owners = { name }, totalNumberOfOwners = 1 } end

test("protected scan: friend in front holds the row; taking them off the list frees it at once", function()
  local ns = scanOre({ by("Bob Smith", 100), by("Some One", 100) }, "Bob Smith")
  local r = ns.RowFor(ORE_KEY)
  eq(r.status, "protected"); eq(r.held, 100); eq(ns.Rules.PickNext(ns.BuildRows()), nil)
  ns.Unprotect("Bob Smith")
  eq(ns.RowFor(ORE_KEY).status, "notListed")
end)

test("protected scan: a stranger ahead of the friend, and I can take the front", function()
  local ns = scanOre({ by("Some One", 90), by("Bob Smith", 100) }, "Bob Smith")
  local r = ns.RowFor(ORE_KEY)
  eq(r.status, "notListed"); eq(r.price, 90); eq(ns.Rules.PickNext(ns.BuildRows()).key, ORE_KEY)
end)

test("protected scan: listed behind the friend, nothing to cancel", function()
  local mine = { unitPrice = 100, quantity = 1, owners = { "player" }, totalNumberOfOwners = 1, numOwnerItems = 1, containsOwnerItem = true, auctionID = 5 }
  local owned = { { auctionID = 5, itemKey = ORE, buyoutAmount = 100, quantity = 1, status = 0 } }
  local r = scanOre({ by("Bob Smith", 100), mine }, "Bob Smith", owned).RowFor(ORE_KEY)
  eq(r.status, "protected"); eq(#r.targets, 0); eq(r.ahead, 0)
  r = scanOre({ by("Some One", 100), by("Bob Smith", 100), mine }, "Bob Smith", owned).RowFor(ORE_KEY)
  eq(r.status, "undercut"); eq(#r.targets, 1); eq(r.ahead, 2)
end)

test("protected scan: names that come late are waited for", function()
  local rows = { { unitPrice = 100, quantity = 2, owners = {}, totalNumberOfOwners = 1 } }
  local ns, st = scanOre(rows, "Bob Smith")
  eq(ns.scans[ORE_KEY], nil, "waiting")
  rows[1].owners = { "Bob Smith" }
  advance(0.6)
  eq(ns.RowFor(ORE_KEY).status, "protected"); eq(#st.sent, 1)
end)

test("protected scan: no name after one more search: goes on, as a stranger", function()
  local ns, st = scanOre({ { unitPrice = 100, quantity = 2, owners = {}, totalNumberOfOwners = 1 } }, "Bob Smith")
  advance(0.6)
  eq(#st.sent, 2)
  fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
  eq(ns.RowFor(ORE_KEY).status, "notListed")
end)

test("protected scan: the second search gets no answer: the first answer is kept", function()
  local ns, st = scanOre({ { unitPrice = 100, quantity = 2, owners = {}, totalNumberOfOwners = 1 } }, "Bob Smith")
  advance(9)
  truthy(ns.scans[ORE_KEY]); eq(#st.sent, 2); eq(ns.Scanner.IsRunning(), false)
end)

test("protected scan: without a list, missing names cost no time", function()
  local ns, st = scanOre({ { unitPrice = 100, quantity = 2, owners = {} } })
  truthy(ns.scans[ORE_KEY]); eq(#st.sent, 1)
end)
