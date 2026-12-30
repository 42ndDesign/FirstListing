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
-- A frame stub: events, scripts (HookScript chains), parents, visibility (OnShow / OnHide fire when
-- a frame really appears or disappears, through its parents too) and points. Any other Capitalized
-- method exists and does nothing.
-- ---------------------------------------------------------------------------------------------
local eventFrames = {}
local function noop() end
local stubMeta = { __index = function(_, k) if type(k) == "string" and k:find("^%u") then return noop end end }

function newFrame(parent)
  local f = setmetatable({ scripts = {}, events = {}, children = {}, points = {}, shown = true }, stubMeta)
  local function visible(x)
    while x do
      if not x.shown then return false end
      x = x.parent
    end
    return true
  end
  local function tree(x, out)
    out[#out + 1] = { x, visible(x) }
    for _, c in ipairs(x.children) do tree(c, out) end
    return out
  end
  local function change(fn)
    local before = tree(f, {})
    fn()
    for _, e in ipairs(before) do
      local x, was = e[1], e[2]
      local is = visible(x)
      local s = is ~= was and x.scripts[is and "OnShow" or "OnHide"]
      if s then s(x) end
    end
  end
  function f:RegisterEvent(e) self.events[e] = true end
  function f:UnregisterEvent(e) self.events[e] = nil end
  function f:UnregisterAllEvents() self.events = {} end
  function f:SetScript(k, fn) self.scripts[k] = fn end
  function f:HookScript(k, fn)
    local old = self.scripts[k]
    self.scripts[k] = old and function(...) old(...); fn(...) end or fn
  end
  function f:Show() change(function() self.shown = true end) end
  function f:Hide() change(function() self.shown = false end) end
  function f:SetShown(on) if on then self:Show() else self:Hide() end end
  function f:IsShown() return self.shown end
  function f:IsVisible() return visible(self) end
  function f:GetParent() return self.parent end
  function f:SetParent(p)
    change(function()
      if self.parent then
        for i, c in ipairs(self.parent.children) do
          if c == self then table.remove(self.parent.children, i) break end
        end
      end
      self.parent = p
      if p then p.children[#p.children + 1] = self end
    end)
  end
  function f:ClearAllPoints() self.points = {} end
  function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
  function f:GetPoint() return unpack(self.points[1] or {}, 1, 5) end
  function f:CreateFontString() return newFrame(self) end
  function f:CreateTexture() return newFrame(self) end
  -- a child starts one level above its parent and moves with it
  f.level = parent and parent.level and parent.level + 1 or 0
  function f:GetFrameLevel() return self.level end
  function f:SetFrameLevel(n)
    local by = n - self.level
    self.level = n
    for _, c in ipairs(self.children) do c:SetFrameLevel(c.level + by) end
  end
  if parent then f:SetParent(parent) end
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
  _G.CreateFrame = function(_, name, parent, template)
    local f = newFrame(parent)
    if template == "UIPanelCloseButton" then f.level = 510 end -- the template's own fixed level
    if name then _G[name] = f end
    return f
  end
  _G.UIParent = newFrame()
  _G.print = _G.print
  _G.SlashCmdList = {} -- the game makes it; the addon must never reassign it (taint)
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
