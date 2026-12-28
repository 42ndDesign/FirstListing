-- luacheck config for FirstListing (WoW client Lua 5.1)
std = "lua51"
max_line_length = false
exclude_files = { "Libs", ".addon-ci", ".lua", ".luarocks", ".claude", ".release" }

ignore = {
  -- Shadowing and redefining locals: style, not bugs.
  "411", "421", "422", "431", "432",
  "212/self",
}

-- Globals the addon defines: saved variables, slash commands, key bindings.
globals = {
  "FirstListingDB",
  "SlashCmdList", "SLASH_FIRSTLISTING1", "SLASH_FIRSTLISTING2",
  "BINDING_HEADER_FIRSTLISTING", "BINDING_NAME_FIRSTLISTING_POSTNEXT", "BINDING_NAME_FIRSTLISTING_TOGGLE",
  "FirstListing_PostNext", "FirstListing_Toggle",
}

-- WoW API and other addons' globals the addon reads. An unlisted global fails CI, which is
-- how a typo gets caught: add each new API call here as you start using it.
read_globals = {
  "ATTACHMENTS_MAX_RECEIVE", "AuctionHouseFrame", "Auctionator", "C_AuctionHouse", "C_Container",
  "C_Item", "C_Timer", "Countinghouse", "CreateFrame", "date", "debugstack", "Enum",
  "ForeverProfiteer", "GameTooltip", "GetInboxHeaderInfo", "GetInboxInvoiceInfo", "GetInboxItem",
  "GetInboxNumItems", "GetTime", "hooksecurefunc", "InboxFrame", "issecretvalue", "Item",
  "ItemLocation", "LibStub", "MailFrame", "NUM_BAG_SLOTS", "NUM_TOTAL_EQUIPPED_BAG_SLOTS",
  "PlaySound", "SOUNDKIT", "TakeInboxItem", "TakeInboxMoney", "time", "TSM_API", "UIParent",
}

-- The offline tests stub the client: they set any global, and leave some locals unused.
files["tests"] = { global = false, unused = false }
