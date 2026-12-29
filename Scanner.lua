-- The search queue: reads the owned-auctions list, then searches each queued item in turn.
-- Waits on the AH throttle (Auctionator shares it), acts only on results for its own search,
-- sends a search again when the server drops it, asks for more rows until the paging rule
-- says stop, pauses while a post or cancel is waiting for the server, and stops when the AH
-- closes. No frames here.
local _, ns = ...
local R = ns.Rules

local S = {
  queue = {},          -- item keys still to search
  queued = {},         -- [key] = true
  current = nil,       -- { kind = "owned" | "search", ... }
  ownedPending = false,
  total = 0, done = 0, -- progress of the current Scan
}
ns.Scanner = S

local SEARCH_TIMEOUT = 8  -- seconds without an answer before trying again
local SEARCH_TRIES = 2    -- searches sent per item before giving up on it
local KEYINFO_WAIT = 3    -- seconds to wait for the item key's info
local OWNED_TIMEOUT = 5
local MAX_MORE = 20       -- "more rows" requests per item
local NAMES_WAIT = 0.5    -- seconds to wait for seller names that come after the listings

local pump, queueRows

local function api() return C_AuctionHouse end

local function later(d, fn) C_Timer.After(d, fn) end

-- A timeout that only fires if `token` is still the current step.
local function guard(token, d, fn)
  later(d, function() if S.current == token then fn() end end)
end

local function finishStep()
  S.current = nil
  ns.Changed()
  later(0.05, pump)
end

-- ---------------------------------------------------------------------------------------------
-- Owned list
--
-- Any addon's request for the owned list answers everyone (the AH fires one event). So the
-- owned list is asked for only when nobody has asked since it went stale: a hook on
-- QueryOwnedAuctions sees every sender (Subassembly, Auctionator, Blizzard's Auctions tab).
-- Whoever asks first after a post or cancel, the others use the answer. No other addon has
-- to be installed, or to know about this one.
-- ---------------------------------------------------------------------------------------------
-- Counted, not timed: a request and a post can land in the same frame. The list goes stale
-- when a post or cancel is sent (by any addon), not when it completes: the AH answers in
-- order, so a request sent after the post gets the new list, and addons that react to the
-- same "created" event in turn don't throw away each other's requests.
S.asks = 0        -- QueryOwnedAuctions calls so far, by anyone
S.staleAsks = 0   -- asks when the list last went stale: only a later request will do
S.answeredAsks = 0 -- asks when the last answer arrived

local hookedAH
local function hookOwned()
  local AH = api()
  if not AH or hookedAH == AH or not (hooksecurefunc and AH.QueryOwnedAuctions) then return end
  hookedAH = AH
  hooksecurefunc(AH, "QueryOwnedAuctions", function() S.asks = S.asks + 1 end)
  for _, name in ipairs({ "PostItem", "PostCommodity", "CancelAuction" }) do
    if AH[name] then hooksecurefunc(AH, name, function() S.staleAsks = S.asks end) end
  end
end
hookOwned()

local function asked() return S.asks > S.staleAsks end
local function fresh() return S.answeredAsks > S.staleAsks end

local function queryOwned()
  local token = { kind = "owned", urgent = S.ownedUrgent }
  S.current = token
  S.ownedPending = false
  S.ownedUrgent = false
  if fresh() then return finishStep() end
  if asked() then
    -- someone else asked already: wait for that answer, and ask ourselves if it never comes
    guard(token, OWNED_TIMEOUT, function()
      S.staleAsks = S.asks -- that request is lost: ask again
      S.current = nil
      S.ownedPending, S.ownedUrgent = true, token.urgent
      pump()
    end)
    return
  end
  local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
  pcall(api().QueryOwnedAuctions, { { sortOrder = order, reverseSort = false } })
  if hookedAH ~= api() then S.asks = S.asks + 1 end -- no hook: count our own
  guard(token, OWNED_TIMEOUT, finishStep) -- no answer: go on with what we have
end

ns.On("OWNED_AUCTIONS_UPDATED", function()
  if not ns.AHOpen() then return end
  ns.ReadOwned()
  S.answeredAsks = S.asks
  -- an answer to a request sent after the post has the new auction (or the post failed)
  if fresh() and not (ns.Actions and ns.Actions.IsBusy()) then ns.keep = {} end
  if S.current and S.current.kind == "owned" and fresh() then finishStep() else ns.Changed() end
end)

-- ---------------------------------------------------------------------------------------------
-- Searches
-- ---------------------------------------------------------------------------------------------
local finishSearch
local function giveUp(cur)
  if S.current ~= cur then return end
  if cur.have then return finishSearch(cur, cur.have.results, cur.have.full) end
  S.done = S.done + 1
  finishStep()
end

local function send(cur)
  local AH = api()
  if not ns.ThrottleReady() then
    guard(cur, 0.3, function() send(cur) end)
    return
  end
  cur.tries = cur.tries + 1
  cur.more = 0
  cur.sent = GetTime()
  local sortOrder = cur.isCommodity and Enum.AuctionHouseSortOrder.Price or Enum.AuctionHouseSortOrder.Buyout
  AH.SendSearchQuery(cur.itemKey, { { sortOrder = sortOrder, reverseSort = false } }, true)
  local sentAt = cur.sent
  guard(cur, SEARCH_TIMEOUT, function()
    if cur.sent ~= sentAt then return end -- answered and re-sent since
    if cur.tries < SEARCH_TRIES then send(cur) else giveUp(cur) end
  end)
end

local function startSearch(key, itemKey)
  local AH = api()
  local cur = { kind = "search", key = key, itemKey = itemKey, tries = 0, waited = 0 }
  S.current = cur
  local function go()
    if S.current ~= cur then return end
    local info = AH.GetItemKeyInfo and AH.GetItemKeyInfo(itemKey)
    if not info then
      -- the item key's info isn't cached yet; searches for it are ignored until it is
      cur.waited = cur.waited + 0.2
      if cur.waited > KEYINFO_WAIT then return giveUp(cur) end
      later(0.2, go)
      return
    end
    cur.isCommodity = info.isCommodity and true or false
    send(cur)
  end
  go()
end

function finishSearch(cur, results, full)
  ns.scans[cur.key] = { results = results, full = full, t = time() }
  ns.priceEdit[cur.key] = nil
  S.done = S.done + 1
  finishStep()
end

-- The listings are in but the sellers' names that matter aren't: wait a moment and look again,
-- then search once more, then go on without. True while there's something to wait for.
local function waitForNames(cur, results, full)
  cur.have = { results = results, full = full }
  if cur.names == nil then
    cur.names = "waiting"
    guard(cur, NAMES_WAIT, function() cur.names = "waited"; cur.read(cur) end)
  elseif cur.names == "waited" then
    cur.names = "asked"
    send(cur)
  elseif cur.names == "asked" then
    return false
  end
  return true
end

-- Rows read so far; whether to ask for more.
local function handleResults(cur, results, has, full, quantity, requestMore)
  -- the server answers some searches with nothing: send the search again
  if not has or (not full and quantity == 0) then
    if cur.tries < SEARCH_TRIES + 1 then
      send(cur)
    else
      local have = cur.have or { results = results, full = full }
      finishSearch(cur, have.results, have.full)
    end
    return
  end
  ns.MarkProtected(results)
  local _, _, myBest, ownedIDs = ns.OwnedFor(cur.key)
  if not full and cur.more < MAX_MORE
    and not R.ShouldStopPaging(results, myBest, ns.settings.maxItemsAhead, ownedIDs) then
    cur.more = cur.more + 1
    cur.sent = GetTime()
    local sentAt = cur.sent
    requestMore()
    guard(cur, SEARCH_TIMEOUT, function()
      if cur.sent == sentAt then finishSearch(cur, results, false) end
    end)
    return
  end
  if ns.NeedsNames(results, myBest ~= nil) and waitForNames(cur, results, full) then return end
  finishSearch(cur, results, full)
end

local function readCommodity(cur)
  local AH, itemID = api(), cur.itemKey.itemID
  local results = {}
  for i = 1, AH.GetNumCommoditySearchResults(itemID) or 0 do
    local r = AH.GetCommoditySearchResultInfo(itemID, i)
    if r then
      local row = R.FromCommodity(r)
      if row.unit > 0 then results[#results + 1] = ns.ReadSellers(r, row) end
    end
  end
  local has = AH.HasSearchResults(AH.MakeItemKey(itemID))
  local full = AH.HasFullCommoditySearchResults(itemID)
  local quantity = AH.GetCommoditySearchResultsQuantity(itemID) or 0
  handleResults(cur, results, has, full, quantity, function() AH.RequestMoreCommoditySearchResults(itemID) end)
end

local function readItem(cur)
  local AH, itemKey = api(), cur.itemKey
  local results = {}
  for i = 1, AH.GetNumItemSearchResults(itemKey) or 0 do
    local r = AH.GetItemSearchResultInfo(itemKey, i)
    local row = r and R.FromItem(r, cur.key)
    if row then results[#results + 1] = ns.ReadSellers(r, row) end
  end
  local has = AH.HasSearchResults(itemKey)
  local full = AH.HasFullItemSearchResults(itemKey)
  local quantity = AH.GetItemSearchResultsQuantity(itemKey) or 0
  handleResults(cur, results, has, full, quantity, function() AH.RequestMoreItemSearchResults(itemKey) end)
end

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
  local cur = S.current
  if not (cur and cur.kind == "search" and cur.isCommodity and cur.itemKey.itemID == itemID) then return end
  cur.read = readCommodity
  readCommodity(cur)
end)

ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
  local cur = S.current
  if not (cur and cur.kind == "search" and not cur.isCommodity and itemKey and R.KeyString(itemKey) == cur.key) then
    return
  end
  cur.read = readItem
  readItem(cur)
end)

-- ---------------------------------------------------------------------------------------------
-- The queue
-- ---------------------------------------------------------------------------------------------
-- adds rows to the end of the queue (a row already queued stays where it is)
function queueRows(rows)
  for _, r in ipairs(rows) do
    S.itemKeys[r.key] = r.itemKey
    if not S.queued[r.key] then
      S.queue[#S.queue + 1] = r.key
      S.queued[r.key] = true
    end
  end
  S.total = S.done + #S.queue + (S.current and S.current.kind == "search" and 1 or 0)
end

pump = function()
  if S.current or not ns.AHOpen() then return end
  if ns.Actions and ns.Actions.IsBusy() then return end -- Actions pumps again when it clears
  -- Hold(false) pumps again; the owned-list read after a post or cancel isn't held (the Cancel
  -- count needs it, and the mouse is usually still on the button)
  if S.held and not (S.ownedPending and S.ownedUrgent) then return end
  if not ns.ThrottleReady() then
    later(0.3, pump)
    return
  end
  if S.ownedPending then
    if fresh() then S.ownedPending, S.ownedUrgent = false, false else return queryOwned() end
  end
  -- a Scan lists its rows once the owned list is in (items you no longer carry come from it)
  if S.rowsFn then
    local fn = S.rowsFn
    S.rowsFn = nil
    queueRows(fn())
  end
  local key = table.remove(S.queue, 1)
  if not key then return end
  S.queued[key] = nil
  local itemKey = S.itemKeys and S.itemKeys[key]
  if not itemKey then
    S.done = S.done + 1
    return pump()
  end
  startSearch(key, itemKey)
end
S.Pump = pump

-- Hold the scan while the mouse is over Post, Cancel or Post Next, so the AH's throttle is
-- free when the click comes. A search already out still finishes. A hold lets go by itself
-- after HOLD_MAX seconds, so a mouse left resting on a button doesn't stall the scan.
local HOLD_MAX = 5
function S.Hold(on)
  if on then
    local token = {}
    S.held = token
    later(HOLD_MAX, function() if S.held == token then S.Hold(false) end end)
  elseif S.held then
    S.held = nil
    pump()
  end
end

function S.IsRunning()
  return S.current ~= nil or #S.queue > 0 or S.ownedPending or S.rowsFn ~= nil
end

-- Something is out or queued that will use the AH's throttle next (unless held for a click).
-- The action buttons stay off meanwhile, so they don't flash on in the gaps between steps.
function S.WillSend()
  if not ns.AHOpen() then return false end
  if S.current ~= nil or (S.ownedPending and S.ownedUrgent) then return true end
  return not S.held and (S.ownedPending or #S.queue > 0 or S.rowsFn ~= nil)
end

-- A Scan (not just an owned-list read) is under way.
function S.Scanning()
  return S.total > 0 and S.IsRunning()
end

-- Progress of the last Scan: done, total (nil when no scan is running).
function S.Progress()
  if S.Scanning() then return S.done, S.total end
end

-- Scan: the owned list, then every row. rows: a list, or a function that lists them (called
-- once the owned list has been read).
function S.ScanAll(rows)
  S.queue, S.queued, S.itemKeys = {}, {}, {}
  S.done = 0
  if type(rows) == "function" then
    S.rowsFn = rows
    S.total = #rows() -- for the progress text until the real list is made
  else
    S.rowsFn = nil
    S.total = 0
    queueRows(rows)
  end
  S.startedAt = GetTime()
  -- the owned list needn't be newer than the AH opening (or the last post or cancel)
  S.ownedPending = true
  ns.Changed()
  pump()
end

-- A post or cancel went through: read the owned list (the hooks above marked it stale when
-- it was sent; without them, mark it now).
function S.OwnedStale()
  if hookedAH ~= api() then S.staleAsks = S.asks end
  S.ownedPending = true
  S.ownedUrgent = true
end

-- After a post: the owned list, then this item, ahead of the rest of the queue.
function S.Rescan(key, itemKey)
  S.itemKeys = S.itemKeys or {}
  S.itemKeys[key] = itemKey
  if S.queued[key] then
    for i, k in ipairs(S.queue) do
      if k == key then table.remove(S.queue, i) break end
    end
  elseif S.total > 0 and S.IsRunning() then
    S.total = S.total + 1
  end
  table.insert(S.queue, 1, key)
  S.queued[key] = true
  S.OwnedStale()
  pump()
end

-- After a cancel: only the owned list (the scan drops the cancelled auction itself).
function S.RefreshOwned()
  S.OwnedStale()
  pump()
end

-- Opening the tab scans, unless a scan is running or one started less than a minute ago.
local AUTO_SCAN_AGE = 60
function ns.AutoScan()
  if not ns.AHOpen() or S.Scanning() then return false end
  if S.startedAt and GetTime() - S.startedAt < AUTO_SCAN_AGE then return false end
  ns.ScanAll()
  return true
end

function S.Abort()
  S.queue, S.queued = {}, {}
  S.current = nil
  S.rowsFn = nil
  S.ownedPending, S.ownedUrgent = false, false
  S.total, S.done = 0, 0
end

ns.On("AUCTION_HOUSE_SHOW", function()
  -- last visit's results are stale
  ns.scans, ns.priceEdit = {}, {}
  hookOwned()
  S.staleAsks, S.answeredAsks = S.asks, S.asks
  -- another addon may ask first; then this is a no-op
  later(0.5, function() S.ownedPending = true; pump() end)
end)

-- the throttle's state shows on the action buttons
for _, ev in ipairs({ "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT",
  "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" }) do
  ns.On(ev, function() if ns.AHOpen() then ns.Changed() end end)
end
-- the throttle is free: go on at once rather than at the next poll
ns.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() if ns.AHOpen() then pump() end end)

ns.On("AUCTION_HOUSE_CLOSED", function()
  S.Abort()
  S.held = nil
  S.startedAt = nil
  ns.Changed()
end)

function ns.ScanAll()
  if not ns.AHOpen() then return ns.Print("open the Auction House first.") end
  S.ScanAll(function()
    local rows = {}
    for _, r in ipairs(ns.BuildRows()) do
      if not r.ignored then rows[#rows + 1] = r end
    end
    return rows
  end)
end
