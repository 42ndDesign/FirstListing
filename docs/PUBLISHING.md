# Publishing FirstListing to CurseForge

## 1. Before the first release
1. Work through [TESTING.md](TESTING.md) in game.
2. Take 3-4 screenshots for the Images tab: the window with front and undercut rows, a bait row with
   its tooltip, Settings, and Collect AH Mail at the mailbox. Hide character names you don't want public.
3. Create the public repo `42ndDesign/FirstListing` and push `main`. **Actions** > Check should pass.

## 2. Create the CurseForge project
1. https://authors.curseforge.com → **Create Project** → World of Warcraft → Addons.
2. Fill in:
   - **Name:** FirstListing (no addon by that name found on 2026-12-27)
   - **Summary** and **Description:** from `docs/CURSEFORGE_DESCRIPTION.md`
   - **Avatar:** `assets/avatar.png` (400×400) or `assets/avatar-1024.png`
   - **Categories:** Auction & Economy (primary), Mail
   - **License:** MIT
   - **Source:** https://github.com/42ndDesign/FirstListing
3. Submit for moderation.

## 3. Hook up automatic uploads
1. Add the project ID to `FirstListing.toc`, under `X-Website`: `## X-Curse-Project-ID: <id>`.
   Without it, a tag still makes a GitHub release but nothing goes to CurseForge.
2. API token: https://legacy.curseforge.com/account/api-tokens
3. GitHub repo → Settings → Secrets and variables → Actions → `CF_API_KEY` = the token.
4. Commit, then:
   ```
   git tag v0.1.0
   git push origin main v0.1.0
   ```
5. Watch **Actions**: the packager builds `FirstListing-v0.1.0-forever.zip`, makes a GitHub release and
   uploads to CurseForge with `CHANGELOG.md` as the notes. Check the file shows game version
   **1.60.1 (Forever)**; if not, set it by hand or add `with: { args: -g 1.60.1 }` to the packager step.

## Each new version
1. Add a section at the top of `CHANGELOG.md`.
2. Commit, `git tag vX.Y.Z`, `git push origin main vX.Y.Z`.
3. When Blizzard bumps the Forever client, update `## Interface:` in the TOC.

The icon is drawn by `assets/make_icon.py`.
