-- FirstListing core: namespace, saved variables and defaults, event dispatch, small helpers,
-- slash command. No frames here except the single event frame.
local ADDON, ns = ...

ns.ADDON = ADDON

local DEFAULTS = {
  settings = {
    duration = 1,       -- index 1/2/3 = 2h/8h/24h on Forever; short, since we repost often
    maxItemsAhead = 0,  -- more than this many items ahead of my best price = undercut
    baitPct = 75,       -- other sellers' units below this % of where supply starts are bait
    baitDepth = 5,      -- supply "starts" past this many of other sellers' units
    showIgnored = false,
    useTab = false,     -- show as a tab of Blizzard's AH (needs LibAHTab) instead of a window
  },
  ignore = {}, -- [itemKeyString] = true
  qty = {},    -- [itemKeyString] = how many to post
  protected = {}, -- [lower-case name] = name: sellers we don't undercut (Protected.lua)
}

ns.DURATIONS = { "2h", "8h", "24h" }

local function merge(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      merge(dst[k], v)
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
end

function ns.Print(msg)
  print("|cff33ff99FirstListing:|r " .. tostring(msg))
end

-- ---------------------------------------------------------------------------------------------
-- Events: ns.On("EVENT", fn); several handlers per event. "FL_" events are internal (ns.Fire).
-- ---------------------------------------------------------------------------------------------
local events = CreateFrame("Frame")
local handlers = {}

function ns.On(event, fn)
  if not handlers[event] then
    handlers[event] = {}
    if not event:find("^FL_") then events:RegisterEvent(event) end
  end
  table.insert(handlers[event], fn)
end

function ns.Fire(event, ...)
  for _, fn in ipairs(handlers[event] or {}) do fn(...) end
end

events:SetScript("OnEvent", function(_, event, ...) ns.Fire(event, ...) end)

-- Coalesce redraw requests to one per frame.
local changedPending = false
function ns.Changed()
  if changedPending then return end
  changedPending = true
  C_Timer.After(0, function()
    changedPending = false
    ns.Fire("FL_CHANGED")
  end)
end

-- ---------------------------------------------------------------------------------------------
-- Saved variables
-- ---------------------------------------------------------------------------------------------
ns.db = nil
ns.settings = DEFAULTS.settings -- until ADDON_LOADED

ns.On("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  FirstListingDB = FirstListingDB or {}
  -- v2: the default duration went from 24h to 2h; move earlier installs once
  if (FirstListingDB.version or 1) < 2 then
    if FirstListingDB.settings and FirstListingDB.settings.duration == 3 then FirstListingDB.settings.duration = 1 end
    FirstListingDB.version = 2
  end
  -- v3: "suspicious" became bait detection; keep the user's percentage
  if FirstListingDB.version < 3 then
    local st = FirstListingDB.settings
    if st and st.suspiciousPct then st.baitPct, st.suspiciousPct = st.suspiciousPct, nil end
    FirstListingDB.version = 3
  end
  -- v4: the bait % default went from 50 to 75 (a 25% drop in front of a wall is bait); move
  -- installs still on the old default once
  if FirstListingDB.version < 4 then
    local st = FirstListingDB.settings
    if st and st.baitPct == 50 then st.baitPct = 75 end
    FirstListingDB.version = 4
  end
  merge(FirstListingDB, DEFAULTS)
  ns.db = FirstListingDB
  ns.settings = ns.db.settings
  ns.Fire("FL_LOADED")
end)

-- ---------------------------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------------------------
-- Forever marks some values (item counts, tooltip text) as secret: they can't be compared or
-- used in arithmetic by addons. plain(v) returns v, or nil when it's secret.
local isSecret = issecretvalue or function() return false end
function ns.plain(v)
  if v ~= nil and isSecret(v) then return nil end
  return v
end

-- 12345 -> "1g 23s 45c"; plainText leaves out the colours (for edit boxes).
local GOLD, SILVER, COPPER = "|cffffd100g|r", "|cffc7c7cfs|r", "|cffeda55fc|r"
function ns.Money(copper, plainText)
  if copper == nil then return "" end
  copper = math.floor(copper + 0.5)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local gs, ss, cs = GOLD, SILVER, COPPER
  if plainText then gs, ss, cs = "g", "s", "c" end
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. gs end
  if s > 0 then parts[#parts + 1] = s .. ss end
  if c > 0 or #parts == 0 then parts[#parts + 1] = c .. cs end
  return table.concat(parts, " ")
end

function ns.AHOpen()
  return AuctionHouseFrame ~= nil and AuctionHouseFrame:IsShown() and C_AuctionHouse ~= nil
end

function ns.ThrottleReady()
  local AH = C_AuctionHouse
  return not (AH and AH.IsThrottledMessageSystemReady) or AH.IsThrottledMessageSystemReady()
end

-- For the action buttons: the throttle has been free for SETTLE seconds. A scan leaves the
-- throttle free for a split second between searches; without this the buttons flicker.
local SETTLE = 0.25
local lastBusy
function ns.ThrottleSettled()
  if not ns.ThrottleReady() then lastBusy = GetTime() end
  return not lastBusy or GetTime() - lastBusy >= SETTLE
end
ns.On("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", function() lastBusy = GetTime() end)

-- ---------------------------------------------------------------------------------------------
-- Slash command
-- ---------------------------------------------------------------------------------------------
SLASH_FIRSTLISTING1 = "/firstlisting"
SLASH_FIRSTLISTING2 = "/fl"
SlashCmdList = SlashCmdList or {}
-- "/fl protect Name" and "/fl unprotect Name"; without a name, the list.
local function protectCommand(verb, name)
  if name == "" then
    local names = ns.ProtectedNames()
    ns.Print(#names == 0 and "no protected characters. /fl protect <full name> adds one."
      or "protected: " .. table.concat(names, ", "))
  elseif verb == "protect" then
    local added = ns.Protect(name)
    ns.Print(added and (added .. " is protected: you won't be offered to undercut them.") or (name .. " is already protected."))
  else
    local removed = ns.Unprotect(name)
    ns.Print(removed and (removed .. " is no longer protected.") or (name .. " isn't on the protected list."))
  end
end

SlashCmdList.FIRSTLISTING = function(msg)
  msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local verb, rest = msg:match("^(%S+)%s*(.*)$")
  verb = verb and verb:lower()
  if verb == "protect" or verb == "unprotect" then return protectCommand(verb, rest) end
  msg = msg:lower()
  if msg == "scan" then
    if ns.ScanAll then ns.ScanAll() end
  elseif msg == "show" then
    if ns.Show then ns.Show() end
  elseif msg == "trace" then
    if ns.Trace then ns.Trace.Toggle() end
  elseif msg:find("^dump") then
    ns.Dump(msg:match("^dump%s*(.*)$"))
  else
    ns.Print("opens with the Auction House. /fl scan scans every row; "
      .. "/fl show brings the window (or tab) back. /fl protect <name> and /fl unprotect <name> change who you "
      .. "don't undercut. /fl dump <name> prints an item's scan rows and your auctions. "
      .. "/fl trace records who sends AH requests (again to stop).")
  end
end

BINDING_HEADER_FIRSTLISTING = "FirstListing"
BINDING_NAME_FIRSTLISTING_POSTNEXT = "Post Next"
BINDING_NAME_FIRSTLISTING_TOGGLE = "Show / Hide FirstListing"
