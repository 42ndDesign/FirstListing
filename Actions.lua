-- Post and cancel, called from click handlers and the Post Next key binding (both hardware
-- events). After either, nothing else is sent until the server confirms it (or 10 s pass);
-- then the owned list is read again (unless another addon already asked). The item isn't
-- searched again: a post is assumed to land in front of its price in the last scan, and a
-- cancel just drops that auction from it (the next Scan shows any undercut since). A post or
-- cancel that failed or got no answer searches the item again. Nothing here cancels on its
-- own, and nothing chains a cancel into a post. No frames here.
local _, ns = ...
local R = ns.Rules

local A = { busy = nil } -- busy = { kind = "post" | "cancel", key, itemKey, token }
ns.Actions = A

local BUSY_TIMEOUT = 10

function A.IsBusy() return A.busy ~= nil end

local function clear(done)
  local b = A.busy
  if not b then return end
  A.busy = nil
  ns.Changed()
  if not ns.AHOpen() then return end
  if b.kind == "cancel" and done and ns.DropFromScan(b.key, b.auctionID, b.quantity) then
    ns.Scanner.RefreshOwned()
  elseif b.kind == "post" and done and ns.AddToScan(b.key, b.price, b.quantity) then
    ns.Scanner.RefreshOwned()
  else
    ns.Scanner.Rescan(b.key, b.itemKey)
  end
end

local function setBusy(kind, row, remaining)
  local token = { kind = kind, key = row.key, itemKey = row.itemKey, remaining = remaining or 1 }
  A.busy = token
  ns.Changed()
  C_Timer.After(BUSY_TIMEOUT, function() if A.busy == token then clear() end end)
end

local function ready()
  if not ns.AHOpen() then return false end
  if A.busy then return false end
  if not ns.ThrottleReady() then
    ns.Print("the Auction House is busy; try again in a moment.")
    return false
  end
  return true
end

-- Post min(qty, bag count) at the row's price from the first bag slot holding the item.
-- A commodity posts as one auction of that many; an item as that many auctions of one.
function A.Post(row)
  if not row or not row.price or row.price <= 0 or (row.bags or 0) < 1 then return false end
  if not ready() then return false end
  local bag, slot, count = ns.FindSlot(row.key)
  if not bag then return false end
  local AH = C_AuctionHouse
  local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
  local qty = math.min(row.qty or 1, count)
  if AH.GetAvailablePostCount then
    local ok, n = pcall(AH.GetAvailablePostCount, loc)
    n = ok and ns.plain(n)
    if n and n > 0 then qty = math.min(qty, n) end
  end
  if qty < 1 then return false end
  local duration = ns.settings.duration
  local status = AH.GetItemCommodityStatus and AH.GetItemCommodityStatus(loc)
  local commodity
  if status == Enum.ItemCommodityStatus.Commodity then
    commodity = true
  elseif status == Enum.ItemCommodityStatus.Item then
    commodity = false
  else
    -- not known yet: ask the item key instead
    local info = AH.GetItemKeyInfo and AH.GetItemKeyInfo(row.itemKey)
    if not info then
      ns.Print("that item isn't loaded yet; try again in a moment.")
      return false
    end
    commodity = info.isCommodity and true or false
  end
  -- an item posts as qty auctions, each confirmed on its own
  setBusy("post", row, commodity and 1 or qty)
  A.busy.price, A.busy.quantity = row.price, qty
  ns.Keep(row)
  if commodity then
    -- true means the client wants a confirmation first: Blizzard's sell frame shows it
    if AH.PostCommodity(loc, duration, qty, row.price) then
      local f = AuctionHouseFrame and AuctionHouseFrame.CommoditiesSellFrame
      if f and f.CachePendingPost then f:CachePendingPost(loc, duration, qty, row.price) end
    end
  else
    if AH.PostItem(loc, duration, qty, nil, row.price) then
      local f = AuctionHouseFrame and AuctionHouseFrame.ItemSellFrame
      if f and f.CachePendingPost then f:CachePendingPost(loc, duration, qty, nil, row.price) end
    end
  end
  return true
end

-- Cancel one of the row's targets (they count down as the owned list is read again).
function A.Cancel(row)
  if not row or not row.targets or #row.targets == 0 then return false end
  if not ready() then return false end
  local AH = C_AuctionHouse
  for _, t in ipairs(row.targets) do
    if not AH.CanCancelAuction or AH.CanCancelAuction(t.auctionID) then
      setBusy("cancel", row)
      A.busy.auctionID, A.busy.quantity = t.auctionID, t.quantity
      AH.CancelAuction(t.auctionID)
      -- the same sound Auctionator's Cancelling tab plays
      if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPEN) end
      return true
    end
  end
  return false
end

function A.PostNext()
  if not ns.AHOpen() then return false end
  local pick = R.PickNext(ns.BuildRows())
  if not pick then
    ns.Print("nothing to post: every row is in front, protected, unscanned, unpriced or out of stock.")
    return false
  end
  return A.Post(pick)
end

-- Key binding (Bindings.xml)
function FirstListing_PostNext() A.PostNext() end

ns.On("AUCTION_HOUSE_AUCTION_CREATED", function()
  local b = A.busy
  if not (b and b.kind == "post") then return end
  b.remaining = b.remaining - 1
  if b.remaining <= 0 then clear(true) end
end)
ns.On("AUCTION_MULTISELL_UPDATE", function(created, total)
  if A.busy and A.busy.kind == "post" and (created or 0) >= (total or 0) then clear(true) end
end)
ns.On("AUCTION_MULTISELL_FAILURE", function()
  if A.busy and A.busy.kind == "post" then clear() end
end)
ns.On("AUCTION_CANCELED", function()
  if A.busy and A.busy.kind == "cancel" then clear(true) end
end)
ns.On("UI_ERROR_MESSAGE", function()
  if A.busy then clear() end
end)
ns.On("AUCTION_HOUSE_CLOSED", function() A.busy = nil end)
