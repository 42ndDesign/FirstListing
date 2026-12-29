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
  return load_addon({ "Core.lua", "Rules.lua", "Protected.lua", "Prices.lua" }, api), names, waiting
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
