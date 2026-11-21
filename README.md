# BloodTally

A PvP kill and death log with a guild leaderboard, for **World of Warcraft: Forever** (interface 16001).

BloodTally records every player you kill and every time another player kills you, with the details that matter, and lets your guild see who is on top. No setup and no server: it works with the addon running in your guild and nothing else. It uses no combat log and no libraries.

## Features

- **Records** kills, deaths caused by players, and duels (kept apart): who, class, level, their guild at that moment, zone, time and honor gained.
- **Guild leaderboard**: all time and this week, with kills, deaths, K/D and best kill streak.
- **Window** with filters, search, sorting and a detail card for each record. Two themes (Blizzard and dark).
- **English, Spanish and Portuguese (Brazil)**, following the game client by default.

## Privacy

Only your totals (kills, deaths, best streak, this week's numbers and your character name) are shared with your guild. Individual records, the players you killed, zones and times never leave your computer. Sharing can be turned off with `/btally share off`.

## Install

Copy the `BloodTally` folder into `World of Warcraft/_retail_/Interface/AddOns/` (use the folder that matches your game client), or install it from CurseForge.

## Commands

`/btally` opens the window. `/btally help` lists everything: `stats`, `list`, `board`, `sync`, `share`, `theme`, `lang`, `scale`, `opacity`.

## Limitations

- Open-world PvP only. Battlegrounds, arenas and instances are not recorded yet.
- The leaderboard is trust based: each player reports their own totals and nothing verifies them.
- Everyone in the guild needs the addon to appear on the board.
- The Spanish and Portuguese texts have not been reviewed by native speakers. Corrections are welcome.

## License

[MIT](BloodTally/LICENSE)
