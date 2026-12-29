-- What can be posted (bags), what is listed (the owned-auctions list),
-- and the row model the tab draws: one row per item key. No frames here.
local _, ns = ...
local R = ns.Rules

local C = C_Container or {}

ns.owned = {}    -- { { auctionID, key, itemKey, link, unit, quantity, cancellable } }
ns.ownedSeen = false
ns.scans = {}    -- [key] = { results = { {unit, quantity, mine} }, full = bool, t = time }
ns.priceEdit = {} -- [key] = copper the user typed; holds until that item is scanned again
-- [key] = { itemKey, link, icon }: rows just posted. Posting the last of an item empties the
-- bags before the owned list has the new auction; this keeps the row on screen until the
-- owned list is read again after the post (Scanner lets go).
ns.keep = {}

function ns.Keep(row)
  ns.keep[row.key] = { itemKey = row.itemKey, link = row.link, icon = row.icon }
end

local QUEST = 12 -- Enum.ItemClass.Questitem
local POOR = 0

function ns.BagIDs()
  local ids = {}
  local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
  for i = 0, last do ids[#ids + 1] = i end
  return ids
end

local function location(bag, slot)
  return ItemLocation and ItemLocation.CreateFromBagAndSlot and ItemLocation:CreateFromBagAndSlot(bag, slot)
end

local function itemKeyFor(loc)
  local AH = C_AuctionHouse
  if not (loc and AH and AH.GetItemKeyFromItem) then return nil end
  local ok, k = pcall(AH.GetItemKeyFromItem, loc)
  return ok and k or nil
end

local function postable(info, loc)
  if info.isBound or info.quality == POOR then return false end
  local id = ns.plain(info.itemID)
  local classID = id and C_Item and C_Item.GetItemInfoInstant and select(6, C_Item.GetItemInfoInstant(id))
  if classID == QUEST then return false end
  local AH = C_AuctionHouse
  if loc and AH and AH.IsSellItemValid then
    local ok, valid = pcall(AH.IsSellItemValid, loc, false)
    if ok and valid == false then return false end
  end
  return true
end

-- { [key] = { key, itemKey, link, name, icon, count, bag, slot } }: the first slot is the one
-- a post takes from.
function ns.ReadBags()
  local out = {}
  if not C.GetContainerNumSlots then return out end
  for _, bag in ipairs(ns.BagIDs()) do
    for slot = 1, C.GetContainerNumSlots(bag) or 0 do
      local info = C.GetContainerItemInfo(bag, slot)
      local count = info and ns.plain(info.stackCount)
      if info and count and ns.plain(info.itemID) then
        local loc = location(bag, slot)
        local itemKey = itemKeyFor(loc)
        if itemKey and postable(info, loc) then
          local key = R.KeyString(itemKey)
          local e = out[key]
          if e then
            e.count = e.count + count
          else
            out[key] = { key = key, itemKey = itemKey, link = info.hyperlink, icon = info.iconFileID,
              count = count, bag = bag, slot = slot }
          end
        end
      end
    end
  end
  return out
end

-- The first unlocked bag slot holding the item, and how many are in the bags.
function ns.FindSlot(key)
  local e = ns.ReadBags()[key]
  if not e then return nil end
  return e.bag, e.slot, e.count
end

function ns.ReadOwned()
  local AH = C_AuctionHouse
  local list = {}
  local sold = Enum and Enum.AuctionStatus and Enum.AuctionStatus.Sold or 1
  for i = 1, (AH and AH.GetNumOwnedAuctions and AH.GetNumOwnedAuctions()) or 0 do
    local info = AH.GetOwnedAuctionInfo(i)
    if info and info.itemKey and info.status ~= sold then
      local unit = ns.plain(info.buyoutAmount)
      list[#list + 1] = {
        auctionID = info.auctionID,
        key = R.KeyString(info.itemKey),
        itemKey = info.itemKey,
        link = info.itemLink,
        unit = (unit and unit > 0) and unit or nil,
        quantity = ns.plain(info.quantity) or 1,
        cancellable = info.bidder == nil,
      }
    end
  end
  ns.owned = list
  ns.ownedSeen = true
  return list
end

-- My owned auctions of one item, the set of their prices, my best price, and the set of
-- their auction IDs.
function ns.OwnedFor(key)
  local list, prices, best, ids = {}, {}, nil, {}
  for _, a in ipairs(ns.owned) do
    if a.key == key and a.unit then
      list[#list + 1] = a
      prices[a.unit] = true
      if a.auctionID then ids[a.auctionID] = true end
      if not best or a.unit < best then best = a.unit end
    end
  end
  return list, prices, best, ids
end

-- A cancelled auction leaves the last scan of its item, so the item needn't be searched again.
-- False when the scan doesn't have it (then search again).
function ns.DropFromScan(key, auctionID, quantity)
  local scan = ns.scans[key]
  if not (scan and auctionID) then return false end
  for i, r in ipairs(scan.results) do
    if r.auctionID == auctionID and r.mine > 0 then
      local q = math.min(quantity or r.mine, r.mine)
      if q >= r.quantity then
        table.remove(scan.results, i)
      else
        r.quantity, r.mine = r.quantity - q, r.mine - q
      end
      ns.Changed()
      return true
    end
  end
  return false
end

-- A post goes into the last scan of its item without searching again: in front of every
-- auction at its price or higher (the newest auction sorts first at a price). False when the
-- item has no scan (then search it).
function ns.AddToScan(key, price, quantity)
  local scan = ns.scans[key]
  if not (scan and price and quantity and quantity > 0) then return false end
  local at = #scan.results + 1
  for i, r in ipairs(scan.results) do
    if r.unit >= price then at = i break end
  end
  table.insert(scan.results, at, { unit = price, quantity = quantity, mine = quantity })
  ns.priceEdit[key] = nil
  ns.Changed()
  return true
end

-- Name and icon for a row (bags first, then the owned link, then the AH's item key info).
local function describe(_, itemKey, link, icon)
  local name
  if link then name = link:match("%[(.-)%]") end
  local AH = C_AuctionHouse
  if (not name or not icon) and AH and AH.GetItemKeyInfo then
    local info = AH.GetItemKeyInfo(itemKey)
    if info then
      name = name or info.itemName
      icon = icon or info.iconFileID
    end
  end
  return name or ("item " .. itemKey.itemID), icon
end

-- ---------------------------------------------------------------------------------------------
-- The row model
-- ---------------------------------------------------------------------------------------------
function ns.BuildRows()
  local s = ns.settings
  local bags = ns.ReadBags()
  local keys = {}
  for key, e in pairs(bags) do keys[key] = { itemKey = e.itemKey, link = e.link, icon = e.icon } end
  for _, a in ipairs(ns.owned) do
    if not keys[a.key] then keys[a.key] = { itemKey = a.itemKey, link = a.link } end
  end
  for key, k in pairs(ns.keep) do
    if not keys[key] then keys[key] = k end
  end

  local rows = {}
  for key, k in pairs(keys) do
    local ignored = ns.db and ns.db.ignore[key] or false
    if not ignored or s.showIgnored then
      local owned, prices = ns.OwnedFor(key)
      local scan = ns.scans[key]
      local h, histSource = ns.HistPrice(key, k.itemKey, k.link)
      local name, icon = describe(key, k.itemKey, k.link, k.icon)
      local row = {
        key = key, itemKey = k.itemKey, link = k.link, name = name, icon = icon, ignored = ignored,
        bags = bags[key] and bags[key].count or 0,
        qty = (ns.db and ns.db.qty[key]) or 1,
        hist = h, histSource = histSource, listed = #owned > 0, scanned = scan ~= nil,
      }
      local by, byAuction = {}, {}
      if scan then
        ns.MarkProtected(scan.results)
        row.held = R.HeldPrice(scan.results)
        row.front = scan.results[1]
        by, byAuction = R.ItemsAhead(scan.results, scan.full, prices)
        local a = R.RowAhead(by)
        if a then row.myBest, row.ahead, row.partial = a.price, a.ahead, a.partial end
        row.price, row.priceSource = R.Suggest(scan.results, h)
      else
        local _, _, best = ns.OwnedFor(key)
        row.myBest = best
      end
      if ns.priceEdit[key] then row.price, row.priceSource = ns.priceEdit[key], "edit" end
      if scan and not row.held then row.bait = R.Bait(scan.results, ns.RefPrice(key, k.itemKey, k.link, h), s.baitPct, s.baitDepth) end
      row.status = R.Status(row, s)
      row.targets = scan and not row.held and R.CancelTargets(owned, by, s.maxItemsAhead, byAuction) or {}
      rows[#rows + 1] = row
    end
  end
  table.sort(rows, function(a, b)
    if a.name == b.name then return a.key < b.key end
    return a.name < b.name
  end)
  return rows
end

function ns.RowFor(key)
  for _, r in ipairs(ns.BuildRows()) do
    if r.key == key then return r end
  end
end

-- /fl dump <name>: the last scan's rows and my owned auctions for items whose name contains
-- <name>, for diagnosing what the tab shows.
function ns.Dump(filter)
  filter = (filter or ""):lower()
  if filter == "" then return ns.Print("/fl dump <part of an item name>") end
  local found = false
  for _, r in ipairs(ns.BuildRows()) do
    if r.name:lower():find(filter, 1, true) then
      found = true
      ns.Print(("%s [%s] status=%s ahead=%s%s best=%s price=%s targets=%d"):format(r.name, r.key, r.status,
        r.partial and ">" or "", tostring(r.ahead), tostring(r.myBest), tostring(r.price), #r.targets))
      local scan = ns.scans[r.key]
      if scan then
        ns.Print(("  scan: %d rows, full=%s"):format(#scan.results, tostring(scan.full)))
        for i, x in ipairs(scan.results) do
          if i > 15 then ns.Print("  ...") break end
          ns.Print(("  %d. %s x%d mine=%d id=%s sellers=%s/%s account=%s protected=%s"):format(i, ns.Money(x.unit),
            x.quantity, x.mine, tostring(x.auctionID), table.concat(x.sellers or {}, ","), tostring(x.sellerCount),
            tostring(x.account), tostring(x.friend)))
        end
      else
        ns.Print("  not scanned")
      end
      for _, a in ipairs(ns.owned) do
        if a.key == r.key then
          ns.Print(("  owned: id=%s %s x%d cancellable=%s"):format(tostring(a.auctionID), ns.Money(a.unit),
            a.quantity, tostring(a.cancellable)))
        end
      end
    end
  end
  if not found then ns.Print("no row matches \"" .. filter .. "\".") end
end

ns.On("AUCTION_HOUSE_SHOW", function() ns.keep = {} end)
ns.On("BAG_UPDATE_DELAYED", function() if ns.AHOpen() then ns.Changed() end end)
