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
