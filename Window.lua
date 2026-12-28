-- Where the content (UI.lua) is shown: FirstListing's own window, or a tab at the bottom of
-- Blizzard's AH when the setting is on, LibAHTab is loaded (Auctionator ships it) and Blizzard's
-- window is on screen. Other AH addons park that window far off screen while theirs is open.
local _, ns = ...
local R = ns.Rules

local TAB_ID = "FirstListing"
local content, window, holder
local host            -- "window" | "tab": where the content is now
local atAH = false
local openedAt        -- when this AH visit started
local closed = false  -- the user closed the window this visit

local function tabLib()
  return LibStub and LibStub("LibAHTab-1-0", true) or nil
end
function ns.TabAvailable() return tabLib() ~= nil end

-- The automatic scan, once the owned-list read on AH open has had a moment. Asked for when the
-- window opens or the tab is selected, never when the content moves (a scan clears typed prices).
local function scanSoon()
  C_Timer.After(0.6, function()
    if atAH and content:IsVisible() then ns.AutoScan() end
  end)
end

-- ---------------------------------------------------------------------------------------------
-- The two hosts
-- ---------------------------------------------------------------------------------------------
local function closeWindow()
  closed = true
  window:Hide()
end

local function openWindow()
  closed = false
  window:Show()
  scanSoon()
end

local function makeWindow()
  if window then return end
  window = CreateFrame("Frame", "FirstListingWindow", UIParent, "BackdropTemplate")
  window:Hide()
  window:SetSize(840, 500)
  window:SetFrameStrata("HIGH") -- as Profiteer's main window, or ours could open underneath it
  window:SetToplevel(true)
  window:SetFrameLevel(1000) -- Profiteer lifts its windows (to 910 at most) shortly after they open
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:SetDontSavePosition(true) -- ns.db.window keeps it
  window:EnableMouse(true)
  if window.SetBackdrop then
    window:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    window:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
  end
  local w = ns.db.window
  if w and w.point then
    window:SetPoint(w.point, UIParent, w.rel or w.point, w.x or 0, w.y or 0)
  else
    window:SetPoint("CENTER")
  end

  local bar = CreateFrame("Frame", nil, window)
  bar:SetPoint("TOPLEFT", 4, -4)
  bar:SetPoint("TOPRIGHT", -30, -4)
  bar:SetHeight(20)
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() window:StartMoving() end)
  bar:SetScript("OnDragStop", function()
    window:StopMovingOrSizing()
    local point, _, rel, x, y = window:GetPoint()
    ns.db.window = { point = point, rel = rel, x = x, y = y }
  end)
  window.bar = bar
  local title = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("LEFT", 8, 0)
  title:SetText("FirstListing")

  window.close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
  window.close:SetPoint("TOPRIGHT", 0, 0)
  window.close:SetFrameLevel(window:GetFrameLevel() + 10) -- its template sets a fixed level, below ours
  window.close:SetScript("OnClick", closeWindow)
end

-- LibAHTab shows and hides the frame it's given, so it gets this holder, never the content.
local function makeTab()
  if holder then return end
  holder = CreateFrame("Frame", nil, AuctionHouseFrame)
  holder:Hide()
  holder:SetAllPoints()
  holder.note = holder:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  holder.note:SetPoint("CENTER")
  holder.note:SetText("FirstListing is in its own window.")
  holder:SetScript("OnShow", function() if host == "tab" then scanSoon() end end)
  tabLib():CreateTab(TAB_ID, holder, "FirstListing", "FirstListing")
end

local function attach(parent, bottom)
  content:SetParent(parent)
  content:ClearAllPoints()
  content:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, -26)
  content:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -4, bottom)
  content:Show()
end

local function setHost(new)
  if new == host then return end
  host = new
  if new == "tab" then
    makeTab()
    holder.note:Hide()
    if window then window:Hide() end
    attach(holder, 27) -- the same content area as Auctionator's tabs
  else
    makeWindow()
    if holder then holder.note:Show() end
    attach(window, 4)
    if not closed then window:Show() end
    -- another addon moved Blizzard's window as the AH opened: this is still the opening
    if GetTime() - openedAt < 1 then scanSoon() end
  end
end

-- ---------------------------------------------------------------------------------------------
-- Which host
-- ---------------------------------------------------------------------------------------------
-- Whether Blizzard's AH window is on screen; nil while its layout isn't ready.
local function ahOnScreen()
  local f = AuctionHouseFrame
  local l, r, t, b = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
  if not (l and r and t and b) then return nil end
  local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
  return R.OnScreen(l * s, r * s, t * s, b * s, UIParent:GetWidth(), UIParent:GetHeight())
end

local function place(isRetry)
  if not (atAH and ns.AHOpen()) then return end
  if not content then content = ns.BuildContent(UIParent) end
  local on = ahOnScreen()
  if on == nil then
    on = host == "tab" -- keep the host (the window when there is none yet), and look once more
    if not isRetry then C_Timer.After(0.1, function() place(true) end) end
  end
  setHost(R.Host(ns.settings.useTab, ns.TabAvailable(), on))
  -- LibAHTab can't remove a tab, only its button can be hidden
  if holder then tabLib():GetButton(TAB_ID):SetShown(ns.settings.useTab) end
end
function ns.PlaceContent() place() end

local hooked, pending = nil, false
local function watchFrame()
  if hooked == AuctionHouseFrame then return end
  hooked = AuctionHouseFrame
  hooksecurefunc(AuctionHouseFrame, "SetPoint", function()
    if pending or not atAH then return end
    pending = true
    C_Timer.After(0, function() pending = false; place() end)
  end)
end

-- ---------------------------------------------------------------------------------------------
-- Show, toggle, open and close with the AH
-- ---------------------------------------------------------------------------------------------
function ns.Show()
  if not (atAH and ns.AHOpen()) then return ns.Print("open the Auction House first.") end
  place()
  if host == "tab" then tabLib():SetSelected(TAB_ID) else openWindow() end
end

-- Key binding (Bindings.xml)
function FirstListing_Toggle()
  if host == "window" and window:IsShown() then closeWindow() else ns.Show() end
end

ns.On("AUCTION_HOUSE_SHOW", function()
  atAH, closed, openedAt = true, false, GetTime()
  -- next frame, so Auctionator's tabs come first
  C_Timer.After(0, function()
    if not (atAH and ns.AHOpen()) then return end
    watchFrame()
    openedAt = GetTime() -- the first open of a session can take over a second to get here
    place()
    if host == "window" and not window:IsShown() then openWindow() end
  end)
end)

ns.On("AUCTION_HOUSE_CLOSED", function()
  atAH = false
  if window then window:Hide() end
end)
