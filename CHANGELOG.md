# Changelog

Full history of BloodTally. The game's What's new window (`/btally news`) shows
only the latest versions, with shorter texts (see `BloodTally/Changelog.lua`).

## 0.13.1 (2026-11-26)

- Kills made while in a party or raid are recorded with the group (size, and the
  party members) and shown as "Group kill" in My Records, the detail, `/btally list`
  and chat announcements. In a group the game gives the honorable kill to every
  nearby member, so these may have been landed by someone else. They still count
  in the totals and the leaderboard. Older kills have no group data.
- The detail of a group kill shows the party as chips: a round class icon with a
  gold ring, the name in class colour and "Lv N Class". The header's tooltip
  explains shared kills.
- The record detail card is taller and split in two columns (group info on the
  right); "Also hit you" lists at most four names. My Records shows 10 rows.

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
- The login message now says that `/btally` opens the window and `/btally help`
  lists the commands (it used to say `/btally` listed them).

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

## 0.11.0 (2026-11-21)

- First public release: a log of open-world PvP kills, deaths and duels, with
  vendettas, a guild leaderboard synced between members, a minimap button,
  themes, and English, Spanish and Portuguese.
