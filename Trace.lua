-- /fl trace: records every Auction House request any addon sends (and Blizzard's own AH UI),
-- which addon sent it, and the throttle's answers, to find out what keeps the AH busy.
-- Saved in FirstListingDB.trace so the log can be read from the SavedVariables file.
local _, ns = ...

local T = { on = false }
ns.Trace = T

local MAX = 3000 -- entries kept

-- the requests that go through the AH's throttle (and a few that don't, for context)
local CALLS = {
  "SendSearchQuery", "SendSellSearchQuery", "SendBrowseQuery", "SearchForFavorites", "SearchForItemKeys",
  "RequestMoreBrowseResults", "RequestMoreCommoditySearchResults", "RequestMoreItemSearchResults",
  "RefreshCommoditySearchResults", "RefreshItemSearchResults",
  "QueryOwnedAuctions", "QueryBids", "ReplicateItems",
  "PostItem", "PostCommodity", "CancelAuction", "PlaceBid",
  "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase",
}
local EVENTS = {
  AUCTION_HOUSE_THROTTLED_MESSAGE_SENT = "sent",
  AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED = "answered",
  AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = "DROPPED",
  AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED = "queued",
  AUCTION_HOUSE_THROTTLED_SYSTEM_READY = "ready",
  AUCTION_HOUSE_SHOW = "AH open",
  AUCTION_HOUSE_CLOSED = "AH closed",
}

local log, start, busySince, busyTotal, counts, errors

local function now() return GetTime() - (start or GetTime()) end

local function add(kind, what, who)
  if #log >= MAX then table.remove(log, 1) end
  log[#log + 1] = ("%7.2f %-8s %-34s %s"):format(now(), kind, what, who or "")
end

-- The addon that made the call: the first AddOns/<name>/ in the stack that isn't this file.
local function caller()
  local stack = debugstack and debugstack(3, 12, 0) or ""
  for line in stack:gmatch("[^\n]+") do
    if not line:find("FirstListing[/\\]Trace") then
      local name = line:match("AddOns[/\\]([^/\\]+)[/\\]")
      if name then return name end
    end
  end
  return "?"
end

-- describe an item key or item ID argument
local function item(a)
  if type(a) == "table" and a.itemID then return "item " .. a.itemID end
  if type(a) == "number" then return "item " .. a end
  return ""
end

local hooked = false
local function hook()
  if hooked or not (C_AuctionHouse and hooksecurefunc) then return end
  hooked = true
  for _, name in ipairs(CALLS) do
    if C_AuctionHouse[name] then
      hooksecurefunc(C_AuctionHouse, name, function(a)
        if not T.on then return end
        local who = caller()
        counts[who] = counts[who] or {}
        counts[who][name] = (counts[who][name] or 0) + 1
        add("call", name .. " " .. item(a), who)
      end)
    end
  end
end

local watcher = CreateFrame("Frame")
watcher:SetScript("OnEvent", function(_, event, ...)
  if not T.on then return end
  if event == "UI_ERROR_MESSAGE" then
    local _, msg = ...
    errors[#errors + 1] = ("%.2f %s"):format(now(), tostring(msg))
    add("error", tostring(msg))
    return
  end
  local label = EVENTS[event]
  if label == "sent" then
    busySince = busySince or GetTime()
  elseif label == "ready" and busySince then
    busyTotal = busyTotal + (GetTime() - busySince)
    busySince = nil
  end
  if label == "DROPPED" then counts.dropped = (counts.dropped or 0) + 1 end
  add("event", label)
end)

function T.Start()
  hook()
  log, start, busySince, busyTotal, counts, errors = {}, GetTime(), nil, 0, {}, {}
  for ev in pairs(EVENTS) do pcall(watcher.RegisterEvent, watcher, ev) end
  watcher:RegisterEvent("UI_ERROR_MESSAGE")
  T.on = true
  if ns.db then ns.db.trace = { log = log, startedAt = date and date("%Y-%m-%d %H:%M:%S") } end
  ns.Print("trace on: use the AH as usual, then /fl trace again to stop and see who sent what.")
end

local function summary()
  local secs = math.max(now(), 0.01)
  if busySince then busyTotal = busyTotal + (GetTime() - busySince); busySince = GetTime() end
  local lines = {}
  lines[#lines + 1] = ("%.0f s recorded; the AH's throttle was busy %.0f%% of it; %d dropped; %d errors.")
    :format(secs, 100 * busyTotal / secs, counts.dropped or 0, #errors)
  local who = {}
  for name, c in pairs(counts) do
    if type(c) == "table" then
      local n, parts = 0, {}
      for call, k in pairs(c) do n = n + k; parts[#parts + 1] = call .. " " .. k end
      table.sort(parts)
      who[#who + 1] = { name = name, n = n, text = table.concat(parts, ", ") }
    end
  end
  table.sort(who, function(a, b) return a.n > b.n end)
  for _, w in ipairs(who) do
    lines[#lines + 1] = ("  %s: %d requests (%s)"):format(w.name, w.n, w.text)
  end
  return lines
end

function T.Stop()
  if not T.on then return end
  T.on = false
  watcher:UnregisterAllEvents()
  local lines = summary()
  if ns.db then
    ns.db.trace = ns.db.trace or {}
    ns.db.trace.summary = lines
    ns.db.trace.log = log
  end
  for _, l in ipairs(lines) do ns.Print(l) end
  ns.Print("the full log is saved in FirstListingDB.trace (written to SavedVariables at /reload or logout).")
end

function T.Toggle()
  if T.on then T.Stop() else T.Start() end
end
