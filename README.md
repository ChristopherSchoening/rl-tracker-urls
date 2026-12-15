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

You can use it in two ways: as a plain Python script, or as a skill for [Claude Code](https://claude.com/claude-code), where you ask for the links in your own words.

## Requirements

- Python 3.8 or newer. There are no packages to install.
- A saved replay. Rocket League only writes a replay file when you save it, after the match or from your match history.

## Use it as a script

Get the code:

```powershell
git clone https://github.com/ChristopherSchoening/rl-tracker-urls.git
cd rl-tracker-urls
```

Links for your most recently saved replay:

```powershell
python scripts/tracker_urls.py
```

Links for a specific replay, by path, file name or replay ID. The first few characters of the ID are enough if only one replay matches:

```powershell
python scripts/tracker_urls.py 0A1B2C3D
```

| Option | What it does |
|---|---|
| `--open` | Also opens every profile in your default browser |
| `--json` | Prints JSON, including Epic account IDs, for use in other tools |
| `--demos <folder>` | Looks for replays in another folder |

By default the script looks in `Documents\My Games\Rocket League\TAGame\Demos`.

## Use it as a Claude Code skill

Clone the repository into your personal skills folder:

```powershell
git clone https://github.com/ChristopherSchoening/rl-tracker-urls.git "$env:USERPROFILE\.claude\skills\rl-tracker-urls"
```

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
- **Switch is untested.** Those links follow the same pattern as the others but have not been tried with a real replay.
- **It works offline.** The script only reads the replay file. It never contacts the tracker site.

This project is not affiliated with Psyonix, Epic Games or Tracker Network.
