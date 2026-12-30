test("default duration is the shortest (index 1 = 2h)", function()
  local ns = load_addon({ "Core.lua" })
  fire("ADDON_LOADED", "FirstListing")
  eq(ns.settings.duration, 1)
end)

test("older saved settings move to 2h once; a later choice sticks", function()
  local ns = load_addon({ "Core.lua" }, { FirstListingDB = { settings = { duration = 3 } } })
  _G.FirstListingDB = { settings = { duration = 3 } }
  fire("ADDON_LOADED", "FirstListing")
  eq(ns.settings.duration, 1, "migrated")
  ns.settings.duration = 2
  local saved = _G.FirstListingDB
  ns = load_addon({ "Core.lua" })
  _G.FirstListingDB = saved
  fire("ADDON_LOADED", "FirstListing")
  eq(ns.settings.duration, 2, "user's choice kept")
end)

test("buttons wait until the throttle has been free a moment", function()
  local ready = true
  local ns = load_addon({ "Core.lua" }, { C_AuctionHouse = { IsThrottledMessageSystemReady = function() return ready end } })
  eq(ns.ThrottleSettled(), true, "never busy")
  ready = false
  eq(ns.ThrottleSettled(), false, "busy now")
  ready = true
  advance(0.17)
  eq(ns.ThrottleSettled(), false, "the gap between two searches of a scan")
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  advance(0.2)
  eq(ns.ThrottleSettled(), false, "the next search went out")
  advance(0.1)
  eq(ns.ThrottleSettled(), true, "settled")
end)

test("v3: the suspicious % carries over to the bait %", function()
  local ns = load_addon({ "Core.lua" })
  _G.FirstListingDB = { version = 2, settings = { suspiciousPct = 30 } }
  fire("ADDON_LOADED", "FirstListing")
  eq(ns.settings.baitPct, 30); eq(ns.settings.suspiciousPct, nil); eq(ns.settings.baitDepth, 5)
end)

test("v4: the bait % default went from 50 to 75; installs still on 50 move, others keep theirs", function()
  local ns = load_addon({ "Core.lua" })
  _G.FirstListingDB = { version = 3, settings = { baitPct = 50 } }
  fire("ADDON_LOADED", "FirstListing")
  eq(ns.settings.baitPct, 75)
  ns = load_addon({ "Core.lua" })
  _G.FirstListingDB = { version = 3, settings = { baitPct = 60 } }
  fire("ADDON_LOADED", "FirstListing")
  eq(ns.settings.baitPct, 60)
  ns = load_addon({ "Core.lua" })
  _G.FirstListingDB = nil
  fire("ADDON_LOADED", "FirstListing")
  eq(ns.settings.baitPct, 75); eq(_G.FirstListingDB.version, 4)
end)

-- Assigning the game's own table, even to itself, taints it: every typed command then runs
-- tainted, and /ginvite is blocked with FirstListing named as the cause.
test("the game's SlashCmdList is never reassigned (that blocks /ginvite)", function()
  local files = 0
  for f in io.lines(ROOT .. "/FirstListing.toc") do
    f = f:match("^([%w_]+%.lua)%s*$")
    if f then
      files = files + 1
      local h = assert(io.open(ROOT .. "/" .. f))
      local src = "\n" .. h:read("*a")
      h:close()
      truthy(not src:find("\n%s*SlashCmdList%s*="), f)
    end
  end
  truthy(files >= 11)
end)
