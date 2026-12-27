-- Pure rules: which search rows count, items ahead of each of my prices, the suggested price,
-- bait, row status, cancel targets and the Post Next pick. No WoW API calls here (tests/test_rules.lua).
local _, ns = ...

local Rules = {}
ns.Rules = Rules

-- "itemID suffix level petSpecies", the row key (as Auctionator's ItemKeyString).
function Rules.KeyString(k)
  return (k.itemID or 0) .. " " .. (k.itemSuffix or 0) .. " " .. (k.itemLevel or 0) .. " " .. (k.battlePetSpeciesID or 0)
end

-- A search row as { unit, quantity, mine }. `mine` is how many of the row's units are mine.
function Rules.FromCommodity(r)
  local q = r.quantity or 0
  local mine = r.numOwnerItems
  if mine == nil then mine = r.containsOwnerItem and q or 0 end
  return { unit = r.unitPrice or 0, quantity = q, mine = math.min(mine, q), auctionID = r.auctionID }
end

local function ownedByMe(r)
  if r.containsOwnerItem then return true end
  for _, o in ipairs(r.owners or {}) do
    if o == "player" then return true end
  end
  return false
end

-- Item rows: only the row's own item key (other suffixes and levels are other rows), and only
-- with a buyout (bid-only auctions can't be bought out, so they aren't in the way).
function Rules.FromItem(r, rowKey)
  if not r.itemKey or Rules.KeyString(r.itemKey) ~= rowKey then return nil end
  local buyout = r.buyoutAmount
  if not buyout or buyout <= 0 then return nil end
  local q = r.quantity or 1
  return { unit = buyout, quantity = q, mine = ownedByMe(r) and q or 0, auctionID = r.auctionID }
end

-- { [unit] = { ahead = n, partial = bool } } for each of my prices.
-- results: relevant rows in server order. full: the scan saw every row. ownedPrices: set of my
-- prices from the owned list, so a price the scan never reached shows as partial.
-- Other sellers' units before my first row at a price count as ahead, and so do other sellers'
-- units in that same row (a newer auction at my price sorts first). My own units never count.
-- Second return: { [auctionID] = ahead } for each of my rows, so two of my auctions at one
-- price with someone between them are told apart.
function Rules.ItemsAhead(results, full, ownedPrices)
  local by, byAuction, others = {}, {}, 0
  for _, r in ipairs(results) do
    local theirs = r.quantity - r.mine
    if r.mine > 0 then
      if not by[r.unit] then by[r.unit] = { ahead = others + theirs, partial = false } end
      if r.auctionID and byAuction[r.auctionID] == nil then byAuction[r.auctionID] = others + theirs end
    end
    others = others + theirs
  end
  if not full and ownedPrices then
    for unit in pairs(ownedPrices) do
      if not by[unit] then by[unit] = { ahead = others, partial = true } end
    end
  end
  return by, byAuction
end

-- My best (lowest) price's entry: { price, ahead, partial }, or nil when I have none.
function Rules.RowAhead(by)
  local best
  for unit in pairs(by) do
    if not best or unit < best then best = unit end
  end
  if not best then return nil end
  return { price = best, ahead = by[best].ahead, partial = by[best].partial }
end

function Rules.FrontPrice(results)
  return results[1] and results[1].unit or nil
end

-- Suggested post price and where it came from: the front price (matching it puts a new
-- auction in front), else Auctionator's price, else nil.
function Rules.Suggest(results, hist)
  local front = Rules.FrontPrice(results)
  if front then return front, "front" end
  if hist then return hist, "history" end
  return nil
end

function Rules.Median(list)
  if #list == 0 then return nil end
  local t = {}
  for i, v in ipairs(list) do t[i] = v end
  table.sort(t)
  local n = #t
  if n % 2 == 1 then return t[(n + 1) / 2] end
  return (t[n / 2] + t[n / 2 + 1]) / 2
end

-- Bait: a few of other sellers' units priced far below where their supply really starts,
-- put there to draw posts that the baiter then buys out and relists higher.
-- The wall is the price of other sellers' (depth+1)th unit in the scan; with depth units or
-- fewer listed there's too little to judge by, and ref (Auctionator's recent price) stands
-- in. Units below pct% of the wall are bait. My own units are never bait.
-- Returns { units, wall, front, source = "listings" | "history" } or nil.
function Rules.Bait(results, ref, pct, depth)
  local wall, seen, units, front = nil, 0, 0, nil
  for _, r in ipairs(results) do
    local theirs = r.quantity - r.mine
    if theirs > 0 then
      seen = seen + theirs
      if not wall and seen > depth then wall = r.unit end
    end
  end
  local source = "listings"
  if not wall then
    if not ref or ref <= 0 then return nil end
    wall, source = ref, "history"
  end
  local limit = wall * pct / 100
  for _, r in ipairs(results) do
    local theirs = r.quantity - r.mine
    if theirs > 0 and r.unit < limit then
      units = units + theirs
      front = front or r.unit
    end
  end
  if units == 0 then return nil end
  return { units = units, wall = wall, front = front, source = source }
end

function Rules.IsUndercut(ahead, partial, maxAhead)
  return partial or (ahead or 0) > maxAhead
end

-- row = { scanned, price, listed, ahead, partial }; settings = { maxItemsAhead }. Bait is a
-- flag beside the status, not a status.
function Rules.Status(row, s)
  if not row.scanned then return "notScanned" end
  if not row.price then return "noPrice" end
  if row.listed then
    if Rules.IsUndercut(row.ahead, row.partial, s.maxItemsAhead) then return "undercut" end
    return "front"
  end
  return "notListed"
end

-- My cancellable owned auctions that are undercut. owned: { auctionID, unit, cancellable },
-- in owned-list order. Matched by auction ID when the scan saw it, else by price.
function Rules.CancelTargets(owned, by, maxAhead, byAuction)
  local out = {}
  for _, a in ipairs(owned) do
    local undercut
    local ahead = byAuction and byAuction[a.auctionID]
    if ahead ~= nil then
      undercut = ahead > maxAhead
    else
      local e = by[a.unit]
      undercut = e and Rules.IsUndercut(e.ahead, e.partial, maxAhead)
    end
    if a.cancellable and undercut then out[#out + 1] = a end
  end
  return out
end

-- Whether a row's Post button is enabled: stock and a price, not busy, not hidden, and not
-- already in front (no need to post again).
function Rules.CanPost(row, busy)
  return not busy and not row.ignored and (row.bags or 0) >= 1 and row.price ~= nil and row.status ~= "front"
end

-- The first row in display order that is undercut or not listed and has stock (never an
-- ignored row, even while ignored rows are shown, and never one with bait: that's the
-- operator's call).
function Rules.PickNext(rows)
  for _, r in ipairs(rows) do
    if not r.ignored and not r.bait and (r.status == "undercut" or r.status == "notListed") and (r.bags or 0) >= 1 then return r end
  end
end

-- Stop asking for more rows once every one of my auctions has been seen (by auction ID; by
-- my best price when the IDs aren't known), or other sellers' units already exceed maxAhead
-- with none of mine yet (then all of mine are undercut). With nothing listed, the front
-- price is enough.
function Rules.ShouldStopPaging(results, myBest, maxAhead, ownedIDs)
  if not myBest then return #results > 0 end
  local others, seenMine, unseen = 0, false, 0
  if ownedIDs then for _ in pairs(ownedIDs) do unseen = unseen + 1 end end
  local seen = {}
  for _, r in ipairs(results) do
    if r.mine > 0 then
      seenMine = true
      if unseen == 0 and r.unit <= myBest then return true end
      if ownedIDs and r.auctionID and ownedIDs[r.auctionID] and not seen[r.auctionID] then
        seen[r.auctionID] = true
        unseen = unseen - 1
        if unseen == 0 then return true end
      end
    end
    others = others + (r.quantity - r.mine)
    if not seenMine and others > maxAhead then return true end
  end
  return false
end

-- Whether any of a frame (edges in screen units) is on the screen; nil while an edge isn't known.
function Rules.OnScreen(left, right, top, bottom, screenW, screenH)
  if not (left and right and top and bottom and screenW and screenH) then return nil end
  return right > 0 and left < screenW and top > 0 and bottom < screenH
end

-- Where the content goes: "tab" or "window".
function Rules.Host(tabWanted, tabAvailable, ahOnScreen)
  return tabWanted and tabAvailable and ahOnScreen and "tab" or "window"
end

-- "1g 2s 3c", "2s", "15" (copper) -> copper; nil when empty, unreadable or zero.
function Rules.ParseMoney(text)
  if type(text) ~= "string" then return nil end
  text = text:lower():gsub("%s+", "")
  if text == "" then return nil end
  local total
  if text:match("^%d+$") then
    total = tonumber(text)
  else
    total = 0
    local rest = text:gsub("(%d+)([gsc])", function(n, u)
      total = total + tonumber(n) * (u == "g" and 10000 or u == "s" and 100 or 1)
      return ""
    end)
    if rest ~= "" then return nil end
  end
  if not total or total <= 0 then return nil end
  return total
end
