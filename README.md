# rl-tracker-urls

Get the [Rocket League Tracker Network](https://rocketleague.tracker.network) profile link of every player in a Rocket League match, straight from the replay file.

```
0A1B2C3D4E5F60718293A4B5C6D7E8F9.replay  |  2026-01-31 20-15-00  |  Online  |  Blue 3 - 2 Orange

Blue
  PlayerOne (Steam): https://rocketleague.tracker.network/rocket-league/profile/steam/<steam id>/overview
  Player Two (Epic): https://rocketleague.tracker.network/rocket-league/profile/epic/Player%20Two/overview

Orange
  Player-Three (PlayStation): https://rocketleague.tracker.network/rocket-league/profile/psn/Player-Three/overview
  PlayerFour (Xbox): https://rocketleague.tracker.network/rocket-league/profile/xbl/PlayerFour/overview
```

It runs on Windows and Linux with nothing to install. You can use it in two ways: as a plain script, or as a skill for [Claude Code](https://claude.com/claude-code), where you ask for the links in your own words.

## Requirements

- **Windows 10 or 11**, or **Linux**. The scripts only use what the system already has: PowerShell on Windows, and `sh`, `awk` and `od` on Linux.
- **A saved replay.** Rocket League only writes a replay file when you save it, after the match or from your match history.

## Use it as a script

Clone the repository, or download it with **Code > Download ZIP** and unpack it. Then open a terminal in that folder.

Links for your most recently saved replay:

```powershell
# Windows
.\scripts\tracker_urls.cmd
```

```sh
# Linux
sh scripts/tracker_urls.sh
```

Links for a specific replay, by path, file name or replay ID. The first few characters of the ID are enough if only one replay matches:

```powershell
# Windows
.\scripts\tracker_urls.cmd 0A1B2C3D
```

```sh
# Linux
sh scripts/tracker_urls.sh 0A1B2C3D
```

The options are the same on both systems:

| Option | What it does |
|---|---|
| `--open` | Also opens every profile in your default browser |
| `--json` | Prints JSON, including Epic account IDs, for use in other tools |
| `--demos <folder>` | Looks for replays in another folder |

By default the script looks in `Documents\My Games\Rocket League\TAGame\Demos`. On Linux it looks for that folder inside your Steam library, where the game runs through Proton. If you use another launcher, such as Heroic or Lutris, pass the folder with `--demos`.

## Use it as a Claude Code skill

Put the repository in your personal skills folder, `.claude/skills/rl-tracker-urls` in your home directory. With Git:

```powershell
# Windows
git clone https://github.com/ChristopherSchoening/rl-tracker-urls.git "$env:USERPROFILE\.claude\skills\rl-tracker-urls"
```

```sh
# Linux
git clone https://github.com/ChristopherSchoening/rl-tracker-urls.git ~/.claude/skills/rl-tracker-urls
```

Without Git, unpack the ZIP there, so that `SKILL.md` is directly inside `rl-tracker-urls`.

Start a new Claude Code session, then type `/rl-tracker-urls` or just ask:

- "tracker links for my last game"
- "who did I just play against? only the opponents"
- "look up the players in replay 0A1B2C3D and open their profiles"

The skill runs on Claude Haiku, which is fast and enough for this job. To use your session's model instead, remove the `model: haiku` line from `SKILL.md`.

To update later, run `git pull` in that folder.

## Good to know

- **The newest replay may not be your last match.** It is the last one you saved. The output shows the match date so you can check.
- **Links can break when a player renames.** Steam links use the permanent Steam ID. Epic, PlayStation, Xbox and Switch links use the name the player had in the match.
- **Some players have no link.** This applies to bots, split-screen guests, and players whose name the game's profanity filter replaced with `****`. The output gives the reason.
- **Not tried for real yet:** Switch players, and finding the replay folder on an actual Linux gaming PC. Both are only tested with made-up data.
- **It works offline.** The script only reads the replay file. It never contacts the tracker site.

## Changing the code

`scripts/tracker_urls.ps1` (Windows, started by `tracker_urls.cmd`) and `scripts/tracker_urls.sh` (Linux) do the same job. When you change one, change the other too, and check that `--json` gives the same result for the same replay.

This project is not affiliated with Psyonix, Epic Games or Tracker Network.
