# BloodTally

A PvP kill and death log with a guild leaderboard, for **World of Warcraft: Forever** (interface 16001).

BloodTally records every player you kill and every time another player kills you, with the details that matter, and lets your guild see who is on top. No setup and no server: it works with the addon running in your guild and nothing else. It uses no combat log and no libraries.

## Features

- **Records** kills, deaths caused by players, and duels (kept apart): who, class, level, their guild at that moment, zone, time and honor gained.
- **Guild leaderboard**, only while you are in a guild: all time and this week, with kills, deaths, K/D and best kill streak. It counts only kills made while in that guild, from members running the addon. Your full history stays in **My records**, whatever guild you were in. Kills made before installing the addon are added to your personal total (from the game's World Honorable Kills statistic) but not to the leaderboard.
- **Group kills**: a kill made with group members near you is marked as such, and its detail shows who was there.
- **Fights**: kills and deaths in a row in the same zone form a fight, listed in their own tab of the window. Each one has a card showing the result, your rivals, tags such as Comeback or Revenge, and a map with the route of the fight. Post it to the guild chat or save it as a screenshot.
- **Vendettas**: mark players by hand and get an alert when one shows up near you, with a running score of kills and deaths against them.
- **Window** with filters, search, sorting and a detail card for each record. Two themes (Blizzard and dark). A What's new tab, and a page in the game's Options > AddOns.
- **English, Spanish and Portuguese (Brazil)**, following the game client by default.

## Privacy

Only your totals for the guild you are in (kills, deaths, best streak, this week's numbers, your character name and the guild name) are shared with that guild. Individual records, the players you killed, zones and times never leave your computer. Sharing can be turned off with `/btally share off`.

## Install

Copy the `BloodTally` folder into `World of Warcraft/_forever_/Interface/AddOns/`, or install it from CurseForge.

## Commands

`/btally` opens the window. `/btally help` lists everything: `stats`, `list`, `fight`, `fights`, `board`, `sync`, `share`, `vendetta`, `welcome`, `news`, `options`, `theme`, `lang`, `scale`, `opacity`.

## Limitations

- Open-world PvP only. Battlegrounds, arenas and instances are not recorded yet.
- The leaderboard is trust based: each player reports their own totals and nothing verifies them.
- Everyone in the guild needs the addon to appear on the board.
- The Spanish and Portuguese texts have not been reviewed by native speakers. Corrections are welcome.

## License

[MIT](BloodTally/LICENSE)
