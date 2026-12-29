<!-- Paste into the CurseForge project's Description (Markdown). -->

**Summary (for the CurseForge summary field, max ~200 chars):**
Keep your auctions in front on WoW Forever. See which ones were undercut, even at the same price, then post, cancel and collect auction mail from one window.

---

# FirstListing

On Forever, the newest auction at a price sorts first. Someone can match your price to the copper
and still sell before you, and a price check alone won't show it. FirstListing reads the listings
in order, tells you how many items are ahead of yours, and gives you a button to fix it.

## What it does

- **One window.** It opens with the Auction House and scans by itself. Every sellable item in your
  bags and every auction you have up gets a row: your price, how many items are ahead, and a status
  such as *front*, *undercut* or *not listed*.
- **Post.** Each row suggests the front price. Matching it puts your new auction first, so you
  don't have to undercut. Type another price if you'd rather.
- **Post Next.** Posts the first row that's undercut or not listed and has stock. Click it, or bind
  a key and keep pressing.
- **Cancel.** Cancels your auctions that someone has got ahead of, one per click. It can tell two of
  your own auctions at the same price apart when someone else's sits between them.
- **Bait warning.** One or two units listed far below everyone else can be there to trick you into
  posting cheap. Those rows turn red and Post Next skips them. You choose how far below counts.
- **Protected characters.** List your friends' characters and FirstListing won't offer to undercut
  them. While one is in front, you stay out. Once a stranger gets in front, you can take it back.
  Characters on your own account are protected automatically.
- **Collect AH Mail.** A button at the mailbox takes the gold and items from auction mail: sales,
  wins, expired, cancelled and outbid. Other mail and COD letters stay where they are.
- **Hide what you don't sell.** Right-click a row and it's skipped from then on.

## Works with other auction addons

None is required. If you have Auctionator, TradeSkillMaster, Countinghouse or Forever Profiteer,
FirstListing asks it for a price when an item has nothing listed, and the tooltip says which addon
the price came from. With Auctionator installed, you can switch FirstListing from a window to a tab
of the Auction House in Settings. It opens over Forever Profiteer's window, and you can drag it
wherever you like.

## Commands

| Command | Effect |
|---|---|
| `/fl` | List the commands |
| `/fl show` | Bring the window (or tab) back after closing it |
| `/fl scan` | Scan every row |
| `/fl protect <name>` | Protect a character, by full name. Without a name, list them |
| `/fl unprotect <name>` | Take a character off the list |
| `/fl dump <name>` | Print an item's scanned listings and your auctions, for bug reports |
| `/fl trace` | Record which addons are sending Auction House requests; again to stop |

Key bindings for **Post Next** and **Show / Hide FirstListing** are under Options > Keybindings >
AddOns > FirstListing.

## Good to know

- Nothing is posted or cancelled without a click or key press, and FirstListing never buys anything.
- It searches your items one at a time, because the order of the listings is the point. A scan with
  a lot of different items takes a while.
- It scans only the items you carry or have listed, not the whole Auction House.
- Seller names come from the game. When it doesn't give one, FirstListing treats that seller as a
  stranger, and the row's tooltip says so.
- There's no price history. Prices are what's listed now.

Source: https://github.com/42ndDesign/FirstListing · MIT license
