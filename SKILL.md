---
name: rl-tracker-urls
model: haiku
description: Get the Rocket League Tracker Network (rltracker, tracker.gg) profile URLs of every player in a Rocket League match, read from a replay/demo file. Use this whenever the user wants tracker links, profiles, ranks or stats pages for the players, opponents or teammates of a Rocket League match, e.g. "who did I just play against", "tracker links for my last game", "look up the players in this replay", or when they give a .replay file and want to look someone up. With no replay given it uses the newest one in the user's Demos folder.
---

# Rocket League tracker URLs

Run the bundled script for the user's system. It is in `scripts/` next to this file and needs nothing installed.

Windows:

```powershell
& "<this skill's folder>\scripts\tracker_urls.cmd" [replay] [--json] [--open] [--demos <folder>]
```

Linux:

```sh
sh "<this skill's folder>/scripts/tracker_urls.sh" [replay] [--json] [--open] [--demos <folder>]
```

- **`replay`**: a path, or a file name / replay ID from the Demos folder (the first few characters are enough if unique). Leave it out when the user names no replay, and the script takes the most recently saved one.
- **`--open`**: opens every profile in the user's default browser. Only use it when they ask for the pages to be opened; by default they want the links to click themselves.
- **`--json`**: use when the result feeds another step. It also has Epic account IDs.
- **`--demos`**: only needed when the script can't find the replay folder itself. It looks in `Documents\My Games\Rocket League\TAGame\Demos`, on Linux inside the Steam (Proton) library.

## Answer format

Start with one line identifying the match (date, score, file name), so the user can tell if it is the wrong one. Then list the players by team (plus spectators, if the script shows any) with the full URL written out, so it can be clicked or copied:

**Blue**
- PlayerOne (Steam): https://rocketleague.tracker.network/rocket-league/profile/steam/7656.../overview

Copy URLs exactly as the script prints them. Names with symbols or non-Latin letters are percent-encoded, and retyping them breaks the link. Include every player, also the user, unless they ask only for opponents or teammates. For a player without a URL (bot, split-screen guest, name censored by the game), give the script's reason.

## Good to know

- Rocket League only writes a replay when the user saves it, so the "newest replay" may not be their last match. The date line makes that visible.
- Steam links use the permanent Steam ID. Epic, PlayStation, Xbox and Switch links use the name at the time of the match, so they can fail if the player has renamed since.
- Don't fetch the tracker pages to check links or read ranks: the site puts automated visitors behind a CAPTCHA. The links are for the user to open.
