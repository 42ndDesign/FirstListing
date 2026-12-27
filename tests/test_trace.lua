-- /fl trace: who sent which AH request, and how busy the throttle was.
local function setup()
  local stack = ""
  local AH = { SendSearchQuery = function() end, QueryOwnedAuctions = function() end }
  local printed = {}
  local ns = load_addon({ "Core.lua", "Trace.lua" }, {
    C_AuctionHouse = AH,
    debugstack = function() return stack end,
    date = function() return "now" end,
    hooksecurefunc = function(t, name, post)
      local orig = t[name]
      t[name] = function(...) local r = orig(...); post(...); return r end
    end,
  })
  fire("ADDON_LOADED", "FirstListing")
  ns.Print = function(s) printed[#printed + 1] = s end
  return ns, AH, function(s) stack = s end, printed
end

test("trace: counts requests per addon and throttle busy time", function()
  local ns, AH, setStack, printed = setup()
  ns.Trace.Toggle()
  setStack('[string "@Interface/AddOns/FirstListing/Trace.lua"]:1: in function\n'
    .. 'Interface/AddOns/Auctionator/Source/AH/Wrappers.lua:74: in function')
  AH.SendSearchQuery({ itemID = 2770 })
  AH.SendSearchQuery({ itemID = 2771 })
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  advance(1)
  fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  setStack("Interface\\AddOns\\FirstListing\\Scanner.lua:49: in function")
  AH.QueryOwnedAuctions({})
  fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
  advance(3)
  ns.Trace.Toggle()
  eq(printed[2]:match("busy (%d+)%%"), "25", "1 s of 4")
  truthy(printed[2]:find("1 dropped"), printed[2])
  truthy(printed[3]:find("Auctionator: 2 requests %(SendSearchQuery 2%)"), printed[3])
  truthy(printed[4]:find("FirstListing: 1 requests %(QueryOwnedAuctions 1%)"), printed[4])
  eq(#ns.db.trace.log, 6, "log saved")
  AH.SendSearchQuery({ itemID = 1 })
  eq(#ns.db.trace.log, 6, "nothing recorded once stopped")
end)
