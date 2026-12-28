# FirstListing

A WoW Forever addon for bank alts. On Forever only the front listing of an item sells, and at
equal price the newest auction sorts first. FirstListing is one window that opens with the Auction House, shows
where each of your auctions stands, and gives a button for each fix: post at the front price,
cancel what's been passed, and collect the AH mail afterwards.

No other auction addon is required. With Auctionator, TSM, Countinghouse or Forever Profiteer
installed, it asks them for a price when an item has nothing listed. With Auctionator it can also
sit in a tab at the bottom of Blizzard's Auction House (Settings > Show as an Auction House tab).

- Player-facing description: `docs/CURSEFORGE_DESCRIPTION.md`
- Releasing: `docs/PUBLISHING.md`
- Design: `docs/superpowers/specs/2026-12-01-firstlisting-design.md`
- Window and price sources: `docs/superpowers/specs/2026-12-27-standalone-window-design.md`
- In-game checklist: `docs/TESTING.md`
- Tests: `uv run --with lupa python3 tests/run.py` and `uv run --with lupa python3 tests/syntax.py`
- Deploy to the game (WSL): `scripts/deploy.sh`, then `/reload`
- Lint: `luacheck $(git ls-files '*.lua')`

MIT © 2026 42nd Design LLC.
