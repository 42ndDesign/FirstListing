-- Minimal test harness with WoW stubs. ROOT is set by run.py.
local results = { pass = 0, fail = 0 }

function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    results.pass = results.pass + 1
    print("PASS " .. name)
  else
    results.fail = results.fail + 1
    print("FAIL " .. name .. ": " .. tostring(err))
  end
end

function eq(actual, expected, msg)
  if actual ~= expected then
    error((msg and (msg .. ": ") or "") .. "expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

function truthy(v, msg)
  if not v then error((msg or "expected truthy") .. ", got " .. tostring(v), 2) end
end

function summary()
  print(string.format("%d passed, %d failed", results.pass, results.fail))
  return results.fail
end

-- ---------------------------------------------------------------------------------------------
-- Fake clock: C_Timer.After callbacks run when advance() passes their time.
-- ---------------------------------------------------------------------------------------------
local clock, timers = 0, {}
function now() return clock end
function advance(dt)
  local target = clock + dt
  while true do
    table.sort(timers, function(a, b) if a.t == b.t then return a.seq < b.seq end return a.t < b.t end)
    local nxt = timers[1]
    if not nxt or nxt.t > target then break end
    table.remove(timers, 1)
    clock = nxt.t
    nxt.fn()
  end
  clock = target
end

-- ---------------------------------------------------------------------------------------------
-- A frame stub good enough for event registration and the scripts Core.lua uses.
-- ---------------------------------------------------------------------------------------------
local eventFrames = {}
local function frameStub()
  local f = { scripts = {}, events = {}, shown = true }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:UnregisterEvent(e) self.events[e] = nil end
  function f:UnregisterAllEvents() self.events = {} end
  function f:SetScript(k, fn) self.scripts[k] = fn end
  function f:HookScript(k, fn) self.scripts[k] = fn end
  function f:Show() self.shown = true end
  function f:Hide() self.shown = false end
  function f:IsShown() return self.shown end
  eventFrames[#eventFrames + 1] = f
  return f
end

-- Fire a WoW event at every frame registered for it.
function fire(event, ...)
  for _, f in ipairs(eventFrames) do
    if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end

-- Loads addon files into a fresh namespace with stubs. `api` overrides globals.
function load_addon(files, api)
  clock, timers, eventFrames = 0, {}, {}
  local seq = 0
  _G.C_Timer = {
    After = function(d, fn) seq = seq + 1; timers[#timers + 1] = { t = clock + d, fn = fn, seq = seq } end,
  }
  _G.GetTime = function() return clock end
  _G.time = function() return math.floor(clock) end
  _G.CreateFrame = function() return frameStub() end
  _G.print = _G.print
  _G.issecretvalue = nil
  _G.InCombatLockdown = function() return false end
  _G.hooksecurefunc = function(t, name, post)
    local orig = t[name]
    t[name] = function(...) local r = orig(...); post(...); return r end
  end
  _G.Enum = {
    AuctionHouseSortOrder = { Price = 0, Name = 1, Level = 2, Bid = 3, Buyout = 4 },
    ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 },
    AuctionStatus = { Active = 0, Sold = 1 },
  }
  _G.FirstListingDB = nil
  _G.C_AuctionHouse = nil
  _G.AuctionHouseFrame = nil
  for _, name in ipairs({ "Auctionator", "TSM_API", "Countinghouse", "ForeverProfiteer", "LibStub", "C_Item", "Item" }) do
    _G[name] = nil
  end
  _G.C_AddOns = nil
  for k, v in pairs(api or {}) do _G[k] = v end
  local ns = {}
  for _, f in ipairs(files) do
    local fh = assert(io.open(ROOT .. "/" .. f, "r"))
    local src = fh:read("*a")
    fh:close()
    local chunk = assert(loadstring(src, "@" .. f))
    chunk("FirstListing", ns)
  end
  return ns
end
