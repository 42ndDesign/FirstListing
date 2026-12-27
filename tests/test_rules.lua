local ns = load_addon({ "Rules.lua" })
local R = ns.Rules

-- results: { unit, quantity, mine }
local function res(unit, quantity, mine) return { unit = unit, quantity = quantity, mine = mine or 0 } end

test("key string", function()
  eq(R.KeyString({ itemID = 2840, itemSuffix = 0, itemLevel = 5, battlePetSpeciesID = 0 }), "2840 0 5 0")
end)

test("commodity row: numOwnerItems, or the whole row when only flagged", function()
  local r = R.FromCommodity({ unitPrice = 120, quantity = 10, numOwnerItems = 3, containsOwnerItem = true })
  eq(r.unit, 120); eq(r.quantity, 10); eq(r.mine, 3)
  r = R.FromCommodity({ unitPrice = 120, quantity = 2, containsOwnerItem = true })
  eq(r.mine, 2)
  r = R.FromCommodity({ unitPrice = 120, quantity = 2 })
  eq(r.mine, 0)
end)

test("item rows: other suffixes and bid-only auctions are dropped", function()
  local key = "100 5 20 0"
  local mk = function(suffix) return { itemID = 100, itemSuffix = suffix, itemLevel = 20, battlePetSpeciesID = 0 } end
  eq(R.FromItem({ itemKey = mk(6), buyoutAmount = 50, quantity = 1, owners = {} }, key), nil)
  eq(R.FromItem({ itemKey = mk(5), buyoutAmount = 0, bidAmount = 10, quantity = 1, owners = {} }, key), nil)
  eq(R.FromItem({ itemKey = mk(5), quantity = 1, owners = {} }, key), nil)
  local r = R.FromItem({ itemKey = mk(5), buyoutAmount = 50, quantity = 1, owners = { "player" } }, key)
  eq(r.unit, 50); eq(r.mine, 1)
  r = R.FromItem({ itemKey = mk(5), buyoutAmount = 50, quantity = 1, owners = { "Someone" } }, key)
  eq(r.mine, 0)
end)

test("items ahead: newer auction at my price counts as ahead", function()
  -- server lists the newest first among equal prices
  local by = R.ItemsAhead({ res(100, 1), res(100, 1, 1), res(120, 5) }, true)
  eq(by[100].ahead, 1); eq(by[100].partial, false)
end)

test("items ahead: mixed commodity row counts others at my price", function()
  local by = R.ItemsAhead({ res(100, 5, 1) }, true)
  eq(by[100].ahead, 4)
end)

test("items ahead: I'm first", function()
  local by = R.ItemsAhead({ res(100, 1, 1), res(100, 3), res(150, 2) }, true)
  eq(by[100].ahead, 0)
end)

test("items ahead: my auctions at several prices; my own don't count", function()
  local by = R.ItemsAhead({ res(90, 2), res(100, 1, 1), res(110, 4), res(120, 1, 1) }, true)
  eq(by[100].ahead, 2)
  eq(by[120].ahead, 6)
end)

test("items ahead: no results, only mine", function()
  local by = R.ItemsAhead({}, true)
  eq(next(by), nil)
  by = R.ItemsAhead({ res(100, 1, 1), res(200, 1, 1) }, true)
  eq(by[100].ahead, 0); eq(by[200].ahead, 0)
end)

test("items ahead: partial scan, my price unseen", function()
  local by = R.ItemsAhead({ res(90, 2), res(95, 3) }, false, { [130] = true })
  eq(by[130].ahead, 5); eq(by[130].partial, true)
  -- full scan, owned price unseen (it sold meanwhile): not reported
  by = R.ItemsAhead({ res(90, 2) }, true, { [130] = true })
  eq(by[130], nil)
end)

test("row ahead is my best price", function()
  local by = R.ItemsAhead({ res(90, 2), res(100, 1, 1), res(110, 4), res(120, 1, 1) }, true)
  local a = R.RowAhead(by)
  eq(a.price, 100); eq(a.ahead, 2)
  eq(R.RowAhead({}), nil)
end)

test("front price and suggestion", function()
  eq(R.FrontPrice({ res(90, 2), res(100, 1, 1) }), 90)
  eq(R.FrontPrice({}), nil)
  local p, src = R.Suggest({ res(90, 2) }, 500)
  eq(p, 90); eq(src, "front")
  p, src = R.Suggest({}, 500)
  eq(p, 500); eq(src, "history")
  p = R.Suggest({}, nil)
  eq(p, nil)
end)

-- bait: a few cheap units far below where other sellers' supply starts
test("bait: a couple of cheap units in front of a wall", function()
  local b = R.Bait({ res(10, 2), res(100, 40), res(105, 10) }, nil, 50, 5)
  truthy(b, "bait")
  eq(b.units, 2); eq(b.wall, 100); eq(b.source, "listings")
end)

test("bait: a real price drop isn't bait (enough units at the low price)", function()
  eq(R.Bait({ res(10, 6), res(100, 40) }, nil, 50, 5), nil)
end)

test("bait: a gradual market isn't bait", function()
  eq(R.Bait({ res(90, 1), res(95, 1), res(100, 20) }, nil, 50, 5), nil)
end)

test("bait: after a pump falls back, listings decide (an old high price doesn't flag)", function()
  -- Auctionator's reference still remembers the pump at 400
  eq(R.Bait({ res(100, 3), res(101, 30) }, 400, 50, 5), nil)
end)

test("bait: my own units are never bait and don't count toward the wall", function()
  eq(R.Bait({ res(10, 3, 3), res(100, 40) }, nil, 50, 5), nil)
  local b = R.Bait({ res(10, 3, 3), res(12, 1), res(100, 40) }, nil, 50, 5)
  eq(b.units, 1)
end)

test("bait: too few listings to judge falls back to the reference price", function()
  local b = R.Bait({ res(10, 1), res(100, 2) }, 100, 50, 5)
  eq(b.units, 1); eq(b.wall, 100); eq(b.source, "history")
  eq(R.Bait({ res(10, 1), res(100, 2) }, nil, 50, 5), nil, "nothing to compare with")
  eq(R.Bait({ res(60, 1), res(100, 2) }, 100, 50, 5), nil, "not that far below")
end)

test("bait: gear (one per listing) counts listings", function()
  local b = R.Bait({ res(10, 1), res(100, 1), res(100, 1), res(101, 1), res(102, 1), res(103, 1), res(104, 1) }, nil, 50, 5)
  eq(b.units, 1); eq(b.wall, 103)
end)

test("median of the recent daily lows", function()
  eq(R.Median({ 100, 400, 90, 110, 95 }), 100)
  eq(R.Median({ 100, 200 }), 150)
  eq(R.Median({}), nil)
end)

local S = { maxItemsAhead = 0, baitPct = 50 }

test("status precedence", function()
  eq(R.Status({ scanned = false, price = 1 }, S), "notScanned")
  eq(R.Status({ scanned = true, price = nil, listed = true, ahead = 5 }, S), "noPrice")
  eq(R.Status({ scanned = true, price = 100, listed = true, ahead = 1 }, S), "undercut")
  eq(R.Status({ scanned = true, price = 100, listed = true, ahead = 0, partial = true }, S), "undercut")
  eq(R.Status({ scanned = true, price = 100, listed = true, ahead = 0 }, S), "front")
  eq(R.Status({ scanned = true, price = 100, listed = true, ahead = 2 }, { maxItemsAhead = 2, baitPct = 50 }), "front")
  eq(R.Status({ scanned = true, price = 10, listed = true, ahead = 0, bait = { units = 1 } }, S), "front", "bait doesn't hide front")
  eq(R.Status({ scanned = true, price = 100, listed = false }, S), "notListed")
end)

test("cancel targets: undercut prices only, skip sold and bid", function()
  local by = R.ItemsAhead({ res(90, 2), res(100, 1, 1), res(100, 1, 1) }, true)
  local owned = {
    { auctionID = 1, unit = 100, cancellable = true },
    { auctionID = 2, unit = 100, cancellable = false },
    { auctionID = 3, unit = 100, cancellable = true },
  }
  local t = R.CancelTargets(owned, by, 0)
  eq(#t, 2); eq(t[1].auctionID, 1); eq(t[2].auctionID, 3)
end)

test("cancel targets: front price is never a target", function()
  local by = R.ItemsAhead({ res(100, 1, 1), res(120, 3), res(130, 1, 1) }, true)
  local owned = { { auctionID = 1, unit = 100, cancellable = true }, { auctionID = 2, unit = 130, cancellable = true } }
  local t = R.CancelTargets(owned, by, 0)
  eq(#t, 1); eq(t[1].auctionID, 2)
end)

test("cancel targets: partial counts as undercut", function()
  local by = R.ItemsAhead({ res(90, 1) }, false, { [130] = true })
  local t = R.CancelTargets({ { auctionID = 9, unit = 130, cancellable = true } }, by, 5)
  eq(#t, 1)
end)

test("post next: first undercut or not-listed row with stock", function()
  local rows = {
    { key = "a", status = "front", bags = 5 },
    { key = "b", status = "notListed", bags = 5, bait = { units = 1 } },
    { key = "c", status = "undercut", bags = 0 },
    { key = "d", status = "notListed", bags = 2 },
    { key = "e", status = "undercut", bags = 2 },
  }
  eq(R.PickNext(rows).key, "d")
  eq(R.PickNext({ rows[1], rows[2] }), nil)
end)

test("paging stop rule", function()
  -- mine seen at my best price
  eq(R.ShouldStopPaging({ res(90, 1), res(100, 1, 1) }, 100, 0), true)
  -- haven't reached it, others already beyond max ahead
  eq(R.ShouldStopPaging({ res(90, 1) }, 100, 0), true)
  eq(R.ShouldStopPaging({ res(90, 1) }, 100, 3), false)
  -- not listed: the front price is enough
  eq(R.ShouldStopPaging({ res(90, 1) }, nil, 3), true)
  eq(R.ShouldStopPaging({}, nil, 3), false)
end)

test("money parsing", function()
  eq(R.ParseMoney("1g 2s 3c"), 10203)
  eq(R.ParseMoney("2s"), 200)
  eq(R.ParseMoney("15"), 15)
  eq(R.ParseMoney("1g5c"), 10005)
  eq(R.ParseMoney(""), nil)
  eq(R.ParseMoney("abc"), nil)
  eq(R.ParseMoney("0"), nil)
end)

test("post next skips ignored rows", function()
  local rows = {
    { key = "a", status = "notListed", bags = 5, ignored = true },
    { key = "b", status = "undercut", bags = 1 },
  }
  eq(R.PickNext(rows).key, "b")
end)

test("post allowed: stock, price, not busy, not hidden, not already in front", function()
  local base = { bags = 2, price = 100, status = "undercut" }
  eq(R.CanPost(base, false), true)
  eq(R.CanPost(base, true), false, "busy")
  eq(R.CanPost({ bags = 0, price = 100, status = "notListed" }, false), false, "no stock")
  eq(R.CanPost({ bags = 2, status = "noPrice" }, false), false, "no price")
  eq(R.CanPost({ bags = 2, price = 100, status = "front" }, false), false, "already in front")
  eq(R.CanPost({ bags = 2, price = 100, status = "undercut", bait = { units = 1 } }, false), true, "bait: your call")
  eq(R.CanPost({ bags = 2, price = 100, status = "front", bait = { units = 1 } }, false), false, "bait, already in front")
  eq(R.CanPost({ bags = 2, price = 100, status = "notScanned" }, false), true)
  eq(R.CanPost({ bags = 2, price = 100, status = "undercut", ignored = true }, false), false, "hidden")
end)

-- rows with auction IDs
local function resA(unit, quantity, mine, id) return { unit = unit, quantity = quantity, mine = mine or 0, auctionID = id } end

test("search rows keep their auction ID", function()
  eq(R.FromCommodity({ unitPrice = 1, quantity = 1, auctionID = 77 }).auctionID, 77)
  local k = { itemID = 1, itemSuffix = 0, itemLevel = 0, battlePetSpeciesID = 0 }
  eq(R.FromItem({ itemKey = k, buyoutAmount = 5, quantity = 1, owners = {}, auctionID = 78 }, "1 0 0 0").auctionID, 78)
end)

test("items ahead per auction: two of mine at one price, someone between", function()
  -- newest first: my repost, their auction, my older one
  local results = { resA(100, 1, 1, 2), resA(100, 1, 0, 50), resA(100, 1, 1, 1) }
  local by, byAuction = R.ItemsAhead(results, true)
  eq(by[100].ahead, 0)
  eq(byAuction[2], 0); eq(byAuction[1], 1)
  local owned = { { auctionID = 1, unit = 100, cancellable = true }, { auctionID = 2, unit = 100, cancellable = true } }
  local t = R.CancelTargets(owned, by, 0, byAuction)
  eq(#t, 1); eq(t[1].auctionID, 1)
end)

test("cancel targets: auction not seen by ID falls back to its price", function()
  local by, byAuction = R.ItemsAhead({ resA(90, 2, 0, 50), resA(100, 1, 1, 9) }, true)
  local t = R.CancelTargets({ { auctionID = 3, unit = 100, cancellable = true } }, by, 0, byAuction)
  eq(#t, 1, "price 100 has 2 ahead")
end)

test("paging continues until every one of my auctions has been seen", function()
  local owned = { [1] = true, [2] = true }
  eq(R.ShouldStopPaging({ resA(100, 1, 1, 2) }, 100, 0, owned), false, "front seen, older not yet")
  eq(R.ShouldStopPaging({ resA(100, 1, 1, 2), resA(100, 1, 0, 9), resA(100, 1, 1, 1) }, 100, 0, owned), true)
  -- none of mine yet and others already beyond max: all of mine are undercut anyway
  eq(R.ShouldStopPaging({ resA(90, 1, 0, 9) }, 100, 0, owned), true)
end)

test("on screen: any part counts; parked far away or not laid out doesn't", function()
  local on = ns.Rules.OnScreen
  eq(on(16, 800, 900, 400, 1920, 1080), true)
  eq(on(-700, 100, 900, 400, 1920, 1080), true, "partly off")
  eq(on(100000, 100800, 101080, 100500, 1920, 1080), false, "parked")
  eq(on(-900, -100, 900, 400, 1920, 1080), false, "off the left edge")
  eq(on(nil, nil, nil, nil, 1920, 1080), nil, "no layout yet")
end)

test("host: the tab only when wanted, available and on screen", function()
  for _, w in ipairs({ true, false }) do
    for _, a in ipairs({ true, false }) do
      for _, o in ipairs({ true, false }) do
        eq(ns.Rules.Host(w, a, o), (w and a and o) and "tab" or "window")
      end
    end
  end
end)
