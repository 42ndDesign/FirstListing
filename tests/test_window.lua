-- Window.lua (with the real UI.lua) against a fake AH frame and a fake LibAHTab.
local FILES = { "Core.lua", "Rules.lua", "Protected.lua", "Prices.lua", "Inventory.lua", "Scanner.lua", "Actions.lua", "UI.lua", "Window.lua" }

-- opts: lib (LibAHTab is loaded), useTab, window (saved position)
local function setup(opts)
  opts = opts or {}
  local st = { left = 16, scans = 0, printed = {} }
  local ah = newFrame()
  ah.shown = false
  function ah:GetLeft() return st.left end
  function ah:GetRight() return st.left and st.left + 800 end
  function ah:GetTop() return st.left and 900 end
  function ah:GetBottom() return st.left and 400 end
  function ah:GetEffectiveScale() return 1 end
  local AH = {
    IsThrottledMessageSystemReady = function() return true end,
    QueryOwnedAuctions = function() end,
    GetNumOwnedAuctions = function() return 0 end,
  }
  local tabs = {}
  local lib = {
    CreateTab = function(_, id, frame) st.created = (st.created or 0) + 1; tabs[id] = { button = newFrame(), frame = frame }; frame:Hide() end,
    GetButton = function(_, id) return tabs[id].button end,
    SetSelected = function(_, id) tabs[id].frame:Hide(); tabs[id].frame:Show() end,
  }
  local ns = load_addon(FILES, {
    AuctionHouseFrame = ah, C_AuctionHouse = AH,
    LibStub = opts.lib and function(name) return name == "LibAHTab-1-0" and lib or nil end or nil,
  })
  function UIParent:GetWidth() return 1920 end
  function UIParent:GetHeight() return 1080 end
  function UIParent:GetEffectiveScale() return 1 end
  _G.FirstListingDB = { version = 4, settings = { useTab = opts.useTab }, window = opts.window }
  fire("ADDON_LOADED", "FirstListing")
  ns.Print = function(m) st.printed[#st.printed + 1] = m end
  local scan = ns.AutoScan
  ns.AutoScan = function() local ran = scan(); if ran then st.scans = st.scans + 1 end return ran end
  st.tab = tabs
  function st.open() ah.shown = true; fire("AUCTION_HOUSE_SHOW"); advance(2) end
  function st.close() fire("AUCTION_HOUSE_CLOSED"); ah.shown = false; advance(2) end
  function st.move(left) st.left = left; ah:SetPoint("TOPLEFT"); advance(0.2) end
  return ns, st, ah
end
local function win() return FirstListingWindow end
local function content() return FirstListingFrame end

test("window: with no AH addon it opens with the AH, scans once and closes with it", function()
  local ns, st = setup()
  st.open()
  truthy(content():IsVisible()); eq(content():GetParent(), win())
  eq(st.scans, 1)
  st.close()
  eq(win():IsShown(), false)
  ns.Show()
  eq(win():IsShown(), false); eq(#st.printed, 1)
end)

test("window: used although Blizzard's window is parked off screen", function()
  local ns, st = setup({ lib = true, useTab = true })
  st.left = 100000
  st.open()
  truthy(content():IsVisible()); eq(content():GetParent(), win()); eq(st.scans, 1)
  eq(st.created, nil, "no tab was needed yet")
end)

test("window: LibAHTab alone doesn't bring the tab; the option is off by default", function()
  local ns, st = setup({ lib = true })
  st.open()
  eq(content():GetParent(), win()); eq(st.created, nil)
end)

test("window: the X is in front of the window", function()
  local _, st = setup()
  st.open()
  truthy(win().close:GetFrameLevel() > win():GetFrameLevel())
end)

test("window: the X lasts for this visit", function()
  local ns, st = setup()
  st.open()
  win().close.scripts.OnClick()
  eq(win():IsShown(), false)
  st.move(100000)
  eq(win():IsShown(), false, "Blizzard's window moving doesn't reopen it")
  st.close(); st.open()
  truthy(win():IsShown(), "next visit")
end)

test("window: the binding toggles it", function()
  local ns, st = setup()
  st.open()
  FirstListing_Toggle(); eq(win():IsShown(), false)
  FirstListing_Toggle(); eq(win():IsShown(), true)
end)

test("window: the position is saved after a drag and restored", function()
  local ns, st = setup()
  st.open()
  win():ClearAllPoints(); win():SetPoint("TOPLEFT", UIParent, "TOPLEFT", 50, -60)
  win().bar.scripts.OnDragStop()
  local saved = FirstListingDB.window
  eq(saved.x, 50); eq(saved.y, -60)
  ns, st = setup({ window = saved })
  st.open()
  local point, _, rel, x, y = win():GetPoint()
  eq(point, "TOPLEFT"); eq(rel, "TOPLEFT"); eq(x, 50); eq(y, -60)
end)

test("tab: used when wanted; selecting it scans", function()
  local ns, st = setup({ lib = true, useTab = true })
  st.open()
  local t = st.tab.FirstListing
  eq(content():GetParent(), t.frame); eq(content():IsVisible(), false); eq(st.scans, 0)
  ns.Show(); advance(1)
  truthy(content():IsVisible()); eq(st.scans, 1)
end)

test("tab: wanted but LibAHTab isn't loaded: the window, and the choice is kept", function()
  local ns, st = setup({ useTab = true })
  st.open()
  eq(content():GetParent(), win()); eq(FirstListingDB.settings.useTab, true)
end)

test("tab: another addon parks Blizzard's window and brings it back; no new scan", function()
  local ns, st = setup({ lib = true, useTab = true })
  st.open(); ns.Show(); advance(120)
  ns.priceEdit.x = 5
  eq(st.scans, 1)
  st.move(100000); advance(2)
  eq(content():GetParent(), win()); truthy(content():IsVisible())
  truthy(st.tab.FirstListing.frame.note:IsShown())
  advance(120)
  st.move(16); advance(2)
  eq(content():GetParent(), st.tab.FirstListing.frame); eq(win():IsShown(), false)
  eq(st.tab.FirstListing.frame.note:IsShown(), false)
  eq(st.scans, 1); eq(ns.priceEdit.x, 5); eq(st.created, 1)
end)

test("tab: parked in the first moment of the visit still opens and scans", function()
  local ns, st, ah = setup({ lib = true, useTab = true })
  ah.shown = true; fire("AUCTION_HOUSE_SHOW"); advance(0.05)
  eq(content():GetParent(), st.tab.FirstListing.frame)
  st.move(100000); advance(2)
  truthy(content():IsVisible()); eq(st.scans, 1)
end)

test("tab: the option switches at once and hides the tab's button", function()
  local ns, st = setup({ lib = true, useTab = true })
  st.open()
  ns.settings.useTab = false; ns.PlaceContent()
  truthy(content():IsVisible()); eq(content():GetParent(), win())
  eq(st.tab.FirstListing.button:IsShown(), false)
  ns.settings.useTab = true; ns.PlaceContent()
  eq(content():GetParent(), st.tab.FirstListing.frame)
  truthy(st.tab.FirstListing.button:IsShown()); eq(st.created, 1)
end)

test("window: Blizzard's window going back as the AH closes changes nothing", function()
  local ns, st, ah = setup({ lib = true, useTab = true })
  st.left = 100000
  st.open()
  fire("AUCTION_HOUSE_CLOSED")
  st.move(16)
  eq(content():GetParent(), win()); eq(win():IsShown(), false)
end)

test("window: Blizzard's layout not ready: the window, then another look", function()
  local ns, st, ah = setup({ lib = true, useTab = true })
  st.left = nil
  ah.shown = true; fire("AUCTION_HOUSE_SHOW"); advance(0.05)
  eq(content():GetParent(), win())
  st.left = 16; advance(0.2)
  eq(content():GetParent(), st.tab.FirstListing.frame)
end)

test("window: a slow first open still scans", function()
  local ns, st, ah = setup()
  local late = 0
  _G.GetTime = function() return now() + late end
  ah.shown = true; fire("AUCTION_HOUSE_SHOW")
  late = 1.5
  advance(2)
  truthy(content():IsVisible()); eq(st.scans, 1)
end)

test("settings: the protected list opens, adds and removes", function()
  local ns, st = setup()
  st.open()
  local panels = {}
  local function find(f) if rawget(f, "Sync") then panels[#panels + 1] = f end; for _, c in ipairs(f.children) do find(c) end end
  find(content())
  eq(#panels, 2)
  local settings, list = panels[1], panels[2]
  if not settings.protected then settings, list = list, settings end
  settings:Show(); eq(list:IsVisible(), false)
  settings.protected.scripts.OnClick()
  truthy(list:IsVisible()); eq(list.rows[1]:IsShown(), false)
  for i = 1, 9 do ns.Protect("Friend " .. i) end
  list:Sync()
  eq(list.rows[1].who, "Friend 1"); eq(list.rows[7].who, "Friend 7")
  for _ = 1, 5 do list.scripts.OnMouseWheel(list, -1) end
  eq(list.rows[7].who, "Friend 9", "scrolls to the end and no further")
  list.rows[7].remove.scripts.OnClick()
  eq(#ns.ProtectedNames(), 8); eq(list.rows[7].who, "Friend 8")
end)

test("row tooltip: who is in front", function()
  local ns, st = setup()
  local lines = {}
  _G.GameTooltip = setmetatable({ AddDoubleLine = function(_, a, b) lines[a] = b end },
    { __index = function() return function() end end })
  local x = { unit = 100, quantity = 2, mine = 0, sellers = { "Bob Smith", "Ann Lee" }, sellerCount = 3 }
  ns.BuildRows = function()
    return { { key = "k", itemKey = {}, name = "Ore", bags = 1, qty = 1, scanned = true, price = 100, status = "protected",
      held = 100, front = x, targets = {} } }
  end
  st.open()
  local function hover()
    local function go(f) if rawget(f, "row") and f.scripts.OnEnter then f.scripts.OnEnter(f) return true end
      for _, c in ipairs(f.children) do if go(c) then return true end end end
    truthy(go(content()))
    return lines["In front"]
  end
  eq(hover(), "Bob Smith +2")
  x.sellers = {}; eq(hover(), "name not given")
  x.friend = true; eq(hover(), "your account")
  x.mine = 2; eq(hover(), "you")
end)
