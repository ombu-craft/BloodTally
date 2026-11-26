# Changelog

Full history of BloodTally. The game's What's new window (`/btally news`) shows
only the latest versions, with shorter texts (see `BloodTally/Changelog.lua`).

## 0.13.0 (2026-11-26)

- New welcome window, shown once when the addon is installed: the three views,
  plus a quick setup for language, theme, sharing with the guild, the minimap
  button, vendetta alerts and chat announcements. `/btally welcome` shows it again.
- New What's new tab in the same window as the welcome: `/btally news`, the
  button in Settings, or the game's options page. Versions released since your
  last one are marked NEW, and the tab shows a dot until you open it.
- BloodTally has its own page in the game's Options > AddOns, with every setting
  (`/btally options`).
- After an update, the first login prints "updated to vX" in chat instead of
  the usual "loaded" line.
- My Records shows your own level in each fight, as a column and in the detail.

## 0.12.1 (2026-11-23)

- The record detail shows the guild you were in at the time.
- Deaths from before the addon was installed are seeded into your totals; the
  open-world cards are labelled as such.
- Leaderboard: an entry is replaced (not duplicated) when a member's data id changes.
- My Records refreshes after the initial seed.

## 0.12.0 (2026-11-22)

- The leaderboard only works inside a guild and counts only kills made while in it.
- Per-guild totals are synced; guild changes are handled.
- Kills made before the addon was installed count in personal totals.
- Totals can be filtered by guild.
